package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Collection;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import com.tuempresa.agro.finanzas.FinanzasDtos.GastosImputados;
import com.tuempresa.agro.finanzas.FinanzasDtos.LineaImputada;
import com.tuempresa.agro.reportes.Periodo;

/**
 * Imputación de líneas de gasto a un rodeo, animal, lote o activo. Lee esas
 * tablas con SQL (no con sus servicios) para que activos y producción puedan
 * usar este servicio sin crear un ciclo de dependencias.
 */
@Service
public class ImputacionGastos {

    private static final int RECIENTES = 10;

    private final JdbcClient jdbc;

    public ImputacionGastos(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    /** Finca a la que pertenece el destino, o vacío si no existe en el cliente. */
    @Transactional(propagation = Propagation.MANDATORY)
    Optional<UUID> establecimientoDe(UUID clienteId, Destino d, UUID id) {
        return jdbc.sql("SELECT establecimiento_id FROM " + d.tabla + " WHERE id = :id AND cliente_id = :c")
                .param("id", id).param("c", clienteId)
                .query((rs, i) -> rs.getObject(1, UUID.class))
                .optional();
    }

    /** Nombre a mostrar de cada destino usado en las líneas. */
    @Transactional(propagation = Propagation.MANDATORY)
    Map<UUID, String> nombres(UUID clienteId, Collection<ItemComprobante> items) {
        Map<Destino, Set<UUID>> porTipo = new EnumMap<>(Destino.class);
        for (ItemComprobante i : items) {
            if (i.getDestino() != null) {
                porTipo.computeIfAbsent(i.getDestino(), k -> new HashSet<>()).add(i.getDestinoId());
            }
        }
        Map<UUID, String> nombres = new HashMap<>();
        porTipo.forEach((d, ids) -> jdbc.sql("SELECT id, " + d.nombre + " FROM " + d.tabla
                        + " WHERE cliente_id = :c AND id IN (:ids)")
                .param("c", clienteId).param("ids", ids)
                .query((rs, i) -> nombres.put(rs.getObject(1, UUID.class), rs.getString(2)))
                .list());
        return nombres;
    }

    /** Total imputado a un destino por categoría (gastos vigentes, en USD). */
    @Transactional(readOnly = true)
    public Map<CategoriaGasto, BigDecimal> totalesPorCategoria(UUID clienteId, Destino d, UUID id) {
        Map<CategoriaGasto, BigDecimal> totales = new EnumMap<>(CategoriaGasto.class);
        jdbc.sql("""
                SELECT i.categoria, SUM(i.monto_usd)
                FROM item_comprobante i
                JOIN comprobante c ON c.id = i.comprobante_id AND c.cliente_id = i.cliente_id
                WHERE i.cliente_id = :c AND i.%s = :id AND c.estado = 'REGISTRADO'
                GROUP BY i.categoria
                """.formatted(d.columna))
                .param("c", clienteId).param("id", id)
                .query((rs, i) -> totales.put(CategoriaGasto.valueOf(rs.getString(1)), rs.getBigDecimal(2)))
                .list();
        return totales;
    }

    /** Lo gastado en un activo o un lote (gastos vigentes). Solo para quien gestiona: lo decide quien llama. */
    @Transactional(readOnly = true)
    public GastosImputados de(UUID clienteId, Destino d, UUID id) {
        List<LineaImputada> lineas = jdbc.sql("""
                SELECT c.id, c.fecha, i.descripcion, i.categoria, ct.nombre, i.monto_usd
                FROM item_comprobante i
                JOIN comprobante c ON c.id = i.comprobante_id AND c.cliente_id = i.cliente_id
                LEFT JOIN contacto ct ON ct.id = c.contacto_id
                WHERE i.cliente_id = :c AND i.%s = :id AND c.estado = 'REGISTRADO'
                ORDER BY c.fecha DESC, c.creado_en DESC, i.linea
                """.formatted(d.columna))
                .param("c", clienteId).param("id", id)
                .query((rs, i) -> {
                    CategoriaGasto cat = CategoriaGasto.valueOf(rs.getString(4));
                    return new LineaImputada(rs.getObject(1, UUID.class), rs.getObject(2, LocalDate.class),
                            rs.getString(3), cat, cat.etiqueta(), rs.getString(5), rs.getBigDecimal(6));
                })
                .list();
        LocalDate haceUnAnio = LocalDate.now(Periodo.ZONA).minusYears(1);
        BigDecimal total = BigDecimal.ZERO;
        BigDecimal anio = BigDecimal.ZERO;
        for (LineaImputada l : lineas) {
            total = total.add(l.montoUsd());
            if (l.fecha().isAfter(haceUnAnio)) {
                anio = anio.add(l.montoUsd());
            }
        }
        return new GastosImputados(total, anio, lineas.size(),
                new ArrayList<>(lineas.subList(0, Math.min(RECIENTES, lineas.size()))));
    }
}
