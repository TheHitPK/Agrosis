package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.EnumMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.finanzas.FinanzasDtos.PeriodoFinanciero;
import com.tuempresa.agro.finanzas.FinanzasDtos.ResumenFinanciero;
import com.tuempresa.agro.finanzas.FinanzasDtos.TotalCategoria;
import com.tuempresa.agro.finanzas.FinanzasDtos.VentaDto;
import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Ventas de animales, de lotes y de huevos (desde los eventos VENTA y
 * VENTA_HUEVOS de producción, sin los anulados)
 * y resumen financiero por periodo: gastos por categoría, ventas y balance.
 * Todo en USD (los gastos en VES ya guardan su equivalente con la tasa BCV).
 */
@Service
public class ResumenFinancieroService {

    /** Ventas de animales y de lotes (animales o huevos), sin las anuladas. {@code %1$s}: filtro de finca. */
    private static final String SQL_VENTAS = """
            SELECT v.*, n.id AS nota_id, n.numero AS nota_numero FROM (
                SELECT e.id AS evento_id, e.fecha, e.animal_id, NULL::uuid AS lote_id, 'ANIMAL' AS tipo,
                       a.identificacion, a.nombre AS nombre_animal, e.establecimiento_id, e.peso_kg, 1 AS cantidad,
                       CASE WHEN jsonb_typeof(e.datos -> 'precioUsd') = 'number'
                            THEN (e.datos ->> 'precioUsd')::numeric END AS precio_usd,
                       e.datos ->> 'comprador' AS comprador,
                       e.datos ->> 'guiaMovilizacion' AS guia_movilizacion
                FROM evento_animal e
                JOIN animal a ON a.id = e.animal_id AND a.cliente_id = e.cliente_id
                WHERE e.cliente_id = :cliente AND e.tipo = 'VENTA'
                  AND e.fecha >= :desde AND e.fecha < :hasta
                  AND NOT EXISTS (
                      SELECT 1 FROM evento_animal an
                      WHERE an.cliente_id = e.cliente_id AND an.animal_id = e.animal_id
                        AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
                  %1$s
                UNION ALL
                SELECT e.id, e.fecha, NULL::uuid, e.lote_id,
                       CASE WHEN e.tipo = 'VENTA' THEN 'LOTE' ELSE 'HUEVOS' END,
                       l.codigo, NULL, e.establecimiento_id, CASE WHEN e.tipo = 'VENTA' THEN e.kg END, e.cantidad,
                       CASE WHEN jsonb_typeof(e.datos -> 'precioUsd') = 'number'
                            THEN (e.datos ->> 'precioUsd')::numeric END,
                       e.datos ->> 'comprador',
                       e.datos ->> 'guiaMovilizacion'
                FROM evento_lote e
                JOIN lote l ON l.id = e.lote_id AND l.cliente_id = e.cliente_id
                WHERE e.cliente_id = :cliente AND e.tipo IN ('VENTA', 'VENTA_HUEVOS')
                  AND e.fecha >= :desde AND e.fecha < :hasta
                  AND NOT EXISTS (
                      SELECT 1 FROM evento_lote an
                      WHERE an.cliente_id = e.cliente_id AND an.lote_id = e.lote_id
                        AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
                  %1$s
            ) v
            LEFT JOIN nota_entrega_item ni
                   ON ni.cliente_id = :cliente AND ni.evento_id = v.evento_id AND NOT ni.anulada
            LEFT JOIN nota_entrega n ON n.id = ni.nota_id AND n.cliente_id = :cliente
            ORDER BY v.fecha DESC, v.identificacion
            """;

    private static final String SQL_GASTOS = """
            SELECT c.fecha, i.categoria, i.monto_usd
            FROM item_comprobante i
            JOIN comprobante c ON c.id = i.comprobante_id AND c.cliente_id = i.cliente_id
            WHERE c.cliente_id = :cliente AND c.tipo = 'COMPRA' AND c.estado = 'REGISTRADO'
              AND c.fecha >= :desde AND c.fecha < :hasta
              %s
            """;

    /** Pagos de alquileres vigentes (ni el pago ni el alquiler anulados). */
    private static final String SQL_ALQUILERES = """
            SELECT m.fecha, a.sentido, m.monto_usd
            FROM movimiento_alquiler m
            JOIN alquiler a ON a.id = m.alquiler_id AND a.cliente_id = m.cliente_id
            WHERE m.cliente_id = :cliente AND m.tipo = 'PAGO' AND NOT m.anulado AND NOT a.anulado
              AND m.fecha >= :desde AND m.fecha < :hasta
              %s
            """;

    record FilaGasto(LocalDate fecha, CategoriaGasto categoria, BigDecimal montoUsd) {
    }

    record FilaAlquiler(LocalDate fecha, boolean cobrado, BigDecimal montoUsd) {
    }

    private final JdbcClient jdbc;
    private final AccesoEstablecimiento acceso;

    public ResumenFinancieroService(JdbcClient jdbc, AccesoEstablecimiento acceso) {
        this.jdbc = jdbc;
        this.acceso = acceso;
    }

    @Transactional(readOnly = true)
    public List<VentaDto> ventas(UUID establecimientoId, LocalDate desde, LocalDate hasta) {
        UsuarioActual u = UsuarioActual.requerido();
        if (establecimientoId != null) {
            acceso.verificarLectura(establecimientoId);
        }
        LocalDate fin = hasta != null ? hasta.plusDays(1) : LocalDate.now(Periodo.ZONA).plusDays(1);
        LocalDate inicio = desde != null ? desde : fin.minusMonths(12);
        return consultarVentas(u.clienteId(), establecimientoId, inicio, fin);
    }

    @Transactional(readOnly = true)
    public ResumenFinanciero resumen(Periodo periodo, UUID establecimientoId) {
        UsuarioActual u = UsuarioActual.requerido();
        if (establecimientoId != null) {
            acceso.verificarLectura(establecimientoId);
        }
        Periodo.Rango rango = periodo.rangoHasta(LocalDate.now(Periodo.ZONA));

        // Acumuladores por inicio de periodo, en orden.
        Map<LocalDate, Acumulado> porPeriodo = new LinkedHashMap<>();
        for (LocalDate inicio : periodo.inicios(rango)) {
            porPeriodo.put(inicio, new Acumulado());
        }
        Map<CategoriaGasto, BigDecimal> totalesCategoria = new EnumMap<>(CategoriaGasto.class);

        for (FilaGasto g : consultarGastos(u.clienteId(), establecimientoId, rango)) {
            Acumulado a = porPeriodo.get(periodo.inicioDe(g.fecha()));
            if (a == null) {
                continue;
            }
            a.gastos = a.gastos.add(g.montoUsd());
            a.porCategoria.merge(g.categoria(), g.montoUsd(), BigDecimal::add);
            totalesCategoria.merge(g.categoria(), g.montoUsd(), BigDecimal::add);
        }
        for (VentaDto v : consultarVentas(u.clienteId(), establecimientoId, rango.desde(), rango.hasta())) {
            Acumulado a = porPeriodo.get(periodo.inicioDe(v.fecha().atZone(Periodo.ZONA).toLocalDate()));
            if (a == null) {
                continue;
            }
            if (v.tipo() != FinanzasDtos.TipoVenta.HUEVOS) {
                a.cabezas += v.cantidad();
            }
            if (v.pesoKg() != null) {
                a.kg = a.kg.add(v.pesoKg());
            }
            if (v.precioUsd() != null) {
                a.ventas = a.ventas.add(v.precioUsd());
            } else {
                a.sinPrecio++;
            }
        }

        for (FilaAlquiler m : consultarAlquileres(u.clienteId(), establecimientoId, rango)) {
            Acumulado a = porPeriodo.get(periodo.inicioDe(m.fecha()));
            if (a == null) {
                continue;
            }
            if (m.cobrado()) {
                a.cobrados = a.cobrados.add(m.montoUsd());
            } else {
                a.pagados = a.pagados.add(m.montoUsd());
            }
        }

        List<PeriodoFinanciero> periodos = new ArrayList<>();
        BigDecimal totalGastos = BigDecimal.ZERO;
        BigDecimal totalVentas = BigDecimal.ZERO;
        BigDecimal totalCobrados = BigDecimal.ZERO;
        BigDecimal totalPagados = BigDecimal.ZERO;
        for (var e : porPeriodo.entrySet()) {
            Acumulado a = e.getValue();
            BigDecimal balance = a.ventas.add(a.cobrados).subtract(a.gastos).subtract(a.pagados);
            periodos.add(new PeriodoFinanciero(e.getKey(), a.gastos, a.ventas, balance,
                    a.cabezas, a.kg, a.sinPrecio, a.porCategoria, a.cobrados, a.pagados));
            totalGastos = totalGastos.add(a.gastos);
            totalVentas = totalVentas.add(a.ventas);
            totalCobrados = totalCobrados.add(a.cobrados);
            totalPagados = totalPagados.add(a.pagados);
        }
        List<TotalCategoria> categorias = totalesCategoria.entrySet().stream()
                .sorted(Map.Entry.<CategoriaGasto, BigDecimal>comparingByValue(Comparator.reverseOrder()))
                .map(e -> new TotalCategoria(e.getKey(), e.getKey().etiqueta(), e.getValue()))
                .toList();

        return new ResumenFinanciero(periodo, establecimientoId, periodos, categorias, totalGastos, totalVentas,
                totalVentas.add(totalCobrados).subtract(totalGastos).subtract(totalPagados), totalCobrados,
                totalPagados);
    }

    private List<FilaAlquiler> consultarAlquileres(UUID clienteId, UUID establecimientoId, Periodo.Rango rango) {
        var q = jdbc.sql(SQL_ALQUILERES.formatted(establecimientoId == null ? "" : "AND a.establecimiento_id = :est"))
                .param("cliente", clienteId)
                .param("desde", rango.desde())
                .param("hasta", rango.hasta());
        if (establecimientoId != null) {
            q = q.param("est", establecimientoId);
        }
        return q.query((rs, i) -> new FilaAlquiler(
                rs.getObject("fecha", LocalDate.class),
                "DADO".equals(rs.getString("sentido")),
                rs.getBigDecimal("monto_usd"))).list();
    }

    // ------------------------------------------------------------------ consultas

    private List<VentaDto> consultarVentas(UUID clienteId, UUID establecimientoId, LocalDate desde, LocalDate hasta) {
        var q = jdbc.sql(SQL_VENTAS.formatted(establecimientoId == null ? "" : "AND e.establecimiento_id = :est"))
                .param("cliente", clienteId)
                .param("desde", inicioDelDia(desde))
                .param("hasta", inicioDelDia(hasta));
        if (establecimientoId != null) {
            q = q.param("est", establecimientoId);
        }
        return mapearVentas(q);
    }

    /** Las ventas vigentes con esos ids de evento (de cualquier fecha), para las notas de entrega. */
    List<VentaDto> ventasPorEvento(UUID clienteId, Collection<UUID> eventoIds) {
        if (eventoIds.isEmpty()) {
            return List.of();
        }
        return mapearVentas(jdbc.sql(SQL_VENTAS.formatted("AND e.id IN (:ids)"))
                .param("cliente", clienteId)
                .param("desde", inicioDelDia(LocalDate.of(1990, 1, 1)))
                .param("hasta", inicioDelDia(LocalDate.now(Periodo.ZONA).plusYears(1)))
                .param("ids", eventoIds));
    }

    private static List<VentaDto> mapearVentas(JdbcClient.StatementSpec q) {
        return q.query((rs, i) -> new VentaDto(
                rs.getObject("evento_id", UUID.class),
                rs.getObject("fecha", OffsetDateTime.class).toInstant(),
                rs.getObject("animal_id", UUID.class),
                rs.getString("identificacion"),
                rs.getString("nombre_animal"),
                rs.getObject("establecimiento_id", UUID.class),
                rs.getBigDecimal("peso_kg"),
                rs.getBigDecimal("precio_usd"),
                rs.getString("comprador"),
                rs.getString("guia_movilizacion"),
                FinanzasDtos.TipoVenta.valueOf(rs.getString("tipo")),
                rs.getObject("lote_id", UUID.class),
                rs.getInt("cantidad"),
                rs.getObject("nota_id", UUID.class),
                rs.getObject("nota_numero") == null ? null
                        : NotaEntregaService.numeroLegible(rs.getInt("nota_numero")))).list();
    }

    private List<FilaGasto> consultarGastos(UUID clienteId, UUID establecimientoId, Periodo.Rango rango) {
        var q = jdbc.sql(SQL_GASTOS.formatted(establecimientoId == null ? "" : "AND c.establecimiento_id = :est"))
                .param("cliente", clienteId)
                .param("desde", rango.desde())
                .param("hasta", rango.hasta());
        if (establecimientoId != null) {
            q = q.param("est", establecimientoId);
        }
        return q.query((rs, i) -> new FilaGasto(
                rs.getObject("fecha", LocalDate.class),
                CategoriaGasto.valueOf(rs.getString("categoria")),
                rs.getBigDecimal("monto_usd"))).list();
    }

    private static OffsetDateTime inicioDelDia(LocalDate d) {
        return d.atStartOfDay(Periodo.ZONA).toOffsetDateTime();
    }

    private static final class Acumulado {
        BigDecimal gastos = BigDecimal.ZERO;
        BigDecimal ventas = BigDecimal.ZERO;
        BigDecimal kg = BigDecimal.ZERO;
        BigDecimal cobrados = BigDecimal.ZERO;
        BigDecimal pagados = BigDecimal.ZERO;
        int cabezas;
        int sinPrecio;
        final Map<CategoriaGasto, BigDecimal> porCategoria = new EnumMap<>(CategoriaGasto.class);
    }
}
