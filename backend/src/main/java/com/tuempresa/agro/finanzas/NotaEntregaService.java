package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.finanzas.FinanzasDtos.LineaNotaDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaEntregaDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaEntregaRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaResumenDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.TipoVenta;
import com.tuempresa.agro.finanzas.FinanzasDtos.VentaDto;
import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Notas de entrega: documento NO fiscal, numerado por cuenta, que respalda
 * ventas ya registradas (de animales, de lotes o de huevos) mientras no haya
 * máquina fiscal ni imprenta digital. No cambia montos ni el balance: las
 * ventas ya cuentan por sus eventos. Se anula (libera sus ventas), nunca se borra.
 */
@Service
public class NotaEntregaService {

    private final JdbcClient jdbc;
    private final AccesoEstablecimiento acceso;
    private final ResumenFinancieroService ventas;

    public NotaEntregaService(JdbcClient jdbc, AccesoEstablecimiento acceso, ResumenFinancieroService ventas) {
        this.jdbc = jdbc;
        this.acceso = acceso;
        this.ventas = ventas;
    }

    /** "NE-000012". */
    public static String numeroLegible(int numero) {
        return "NE-%06d".formatted(numero);
    }

    private record Receptor(String nombre, String rif, String telefono) {
    }

    @Transactional
    public NotaEntregaDto emitir(NotaEntregaRequest req) {
        UsuarioActual u = UsuarioActual.requerido();
        acceso.verificarEscritura(req.establecimientoId());
        UUID cliente = u.clienteId();

        // Reenvío de la misma nota: devolverla tal cual.
        if (existe(cliente, req.id())) {
            return detalle(req.id());
        }

        Receptor receptor = jdbc.sql("SELECT nombre, rif, telefono FROM contacto WHERE id = :id AND cliente_id = :cliente")
                .param("id", req.contactoId()).param("cliente", cliente)
                .query((rs, i) -> new Receptor(rs.getString(1), rs.getString(2), rs.getString(3)))
                .optional()
                .orElseThrow(() -> invalido("El cliente de la nota no existe"));

        LocalDate hoy = LocalDate.now(Periodo.ZONA);
        LocalDate fecha = req.fecha() != null ? req.fecha() : hoy;
        if (fecha.isAfter(hoy)) {
            throw invalido("La fecha de la nota no puede ser futura");
        }

        Set<UUID> ids = new LinkedHashSet<>(req.eventoIds());
        Map<UUID, VentaDto> porId = ventas.ventasPorEvento(cliente, ids).stream()
                .collect(Collectors.toMap(VentaDto::eventoId, Function.identity(), (a, b) -> a));
        List<VentaDto> elegidas = new ArrayList<>();
        for (UUID id : ids) {
            VentaDto v = porId.get(id);
            if (v == null) {
                throw invalido("Una de las ventas no existe o fue anulada");
            }
            if (!v.establecimientoId().equals(req.establecimientoId())) {
                throw invalido("La venta de " + nombre(v) + " es de otra finca: haz una nota por finca");
            }
            if (v.precioUsd() == null) {
                throw invalido("La venta de " + nombre(v) + " no tiene precio");
            }
            if (v.notaId() != null) {
                throw conflicto("La venta de " + nombre(v) + " ya está en la nota " + v.notaNumero());
            }
            elegidas.add(v);
        }
        elegidas.sort(Comparator.comparing(VentaDto::fecha).thenComparing(VentaDto::identificacion));

        BigDecimal total = elegidas.stream().map(VentaDto::precioUsd).reduce(BigDecimal.ZERO, BigDecimal::add);

        // Correlativo por cuenta, sin saltos ni repetidos aunque emitan dos a la vez.
        jdbc.sql("SELECT pg_advisory_xact_lock(hashtextextended('nota_entrega:' || :cliente, 0))")
                .param("cliente", cliente.toString()).query().singleRow();
        int numero = jdbc.sql("SELECT coalesce(max(numero), 0) + 1 FROM nota_entrega WHERE cliente_id = :cliente")
                .param("cliente", cliente).query(Integer.class).single();

        jdbc.sql("""
                INSERT INTO nota_entrega (id, cliente_id, establecimiento_id, numero, fecha, contacto_id,
                    receptor_nombre, receptor_rif, receptor_telefono, receptor_direccion, tasa_bcv, total_usd,
                    observacion, usuario_id)
                VALUES (:id, :cliente, :est, :numero, :fecha, :contacto, :nombre, :rif, :telefono, :direccion,
                    :tasa, :total, :obs, :usuario)
                """)
                .param("id", req.id()).param("cliente", cliente).param("est", req.establecimientoId())
                .param("numero", numero).param("fecha", fecha).param("contacto", req.contactoId())
                .param("nombre", receptor.nombre()).param("rif", receptor.rif()).param("telefono", receptor.telefono())
                .param("direccion", vacioANull(req.direccion())).param("tasa", req.tasaBcv())
                .param("total", total).param("obs", vacioANull(req.observacion())).param("usuario", u.id())
                .update();

        int linea = 1;
        for (VentaDto v : elegidas) {
            jdbc.sql("""
                    INSERT INTO nota_entrega_item (nota_id, cliente_id, linea, evento_id, origen, descripcion,
                        cantidad, peso_kg, monto_usd)
                    VALUES (:nota, :cliente, :linea, :evento, :origen, :descripcion, :cantidad, :peso, :monto)
                    """)
                    .param("nota", req.id()).param("cliente", cliente).param("linea", linea++)
                    .param("evento", v.eventoId()).param("origen", v.tipo().name())
                    .param("descripcion", descripcion(v)).param("cantidad", v.cantidad())
                    .param("peso", v.pesoKg()).param("monto", v.precioUsd())
                    .update();
        }
        return detalle(req.id());
    }

    @Transactional
    public NotaEntregaDto anular(UUID id, String motivo) {
        NotaEntregaDto nota = detalle(id);
        acceso.verificarEscritura(nota.establecimientoId());
        if ("ANULADA".equals(nota.estado())) {
            throw conflicto("La nota " + nota.numero() + " ya está anulada");
        }
        UUID cliente = UsuarioActual.requerido().clienteId();
        jdbc.sql("""
                UPDATE nota_entrega SET estado = 'ANULADA', motivo_anulacion = :motivo, anulada_en = now()
                WHERE id = :id AND cliente_id = :cliente
                """).param("motivo", motivo.trim()).param("id", id).param("cliente", cliente).update();
        jdbc.sql("UPDATE nota_entrega_item SET anulada = true WHERE nota_id = :id AND cliente_id = :cliente")
                .param("id", id).param("cliente", cliente).update();
        return detalle(id);
    }

    @Transactional(readOnly = true)
    public List<NotaResumenDto> listar(UUID establecimientoId, boolean incluirAnuladas) {
        UsuarioActual u = UsuarioActual.requerido();
        if (establecimientoId != null) {
            acceso.verificarLectura(establecimientoId);
        }
        return jdbc.sql("""
                SELECT n.id, n.numero, n.fecha, n.estado, n.establecimiento_id, e.nombre AS finca,
                       n.receptor_nombre, n.total_usd,
                       (SELECT count(*) FROM nota_entrega_item i WHERE i.nota_id = n.id AND i.cliente_id = n.cliente_id)
                           AS lineas
                FROM nota_entrega n
                JOIN establecimiento e ON e.id = n.establecimiento_id AND e.cliente_id = n.cliente_id
                WHERE n.cliente_id = :cliente
                  AND (CAST(:est AS uuid) IS NULL OR n.establecimiento_id = :est)
                  AND (:todas OR n.estado = 'EMITIDA')
                ORDER BY n.numero DESC
                """)
                .param("cliente", u.clienteId()).param("est", establecimientoId).param("todas", incluirAnuladas)
                .query((rs, i) -> new NotaResumenDto(
                        rs.getObject("id", UUID.class),
                        numeroLegible(rs.getInt("numero")),
                        rs.getObject("fecha", LocalDate.class),
                        rs.getString("estado"),
                        rs.getObject("establecimiento_id", UUID.class),
                        rs.getString("finca"),
                        rs.getString("receptor_nombre"),
                        rs.getBigDecimal("total_usd"),
                        rs.getInt("lineas")))
                .list();
    }

    @Transactional(readOnly = true)
    public NotaEntregaDto detalle(UUID id) {
        UUID cliente = UsuarioActual.requerido().clienteId();
        record Cabecera(UUID id, int numero, LocalDate fecha, String estado, String motivo, UUID est, String finca,
                        String municipio, String estadoFinca, String emisor, String emisorRif, UUID contacto,
                        String receptor, String rif, String telefono, String direccion, BigDecimal tasa,
                        BigDecimal total, String obs, Instant creado) {
        }
        Cabecera c = jdbc.sql("""
                SELECT n.id, n.numero, n.fecha, n.estado, n.motivo_anulacion, n.establecimiento_id,
                       e.nombre AS finca, e.municipio, e.estado AS estado_finca, cl.nombre AS emisor, cl.rif AS emisor_rif,
                       n.contacto_id, n.receptor_nombre, n.receptor_rif, n.receptor_telefono, n.receptor_direccion,
                       n.tasa_bcv, n.total_usd, n.observacion, n.creado_en
                FROM nota_entrega n
                JOIN establecimiento e ON e.id = n.establecimiento_id AND e.cliente_id = n.cliente_id
                JOIN cliente cl ON cl.id = n.cliente_id
                WHERE n.id = :id AND n.cliente_id = :cliente
                """)
                .param("id", id).param("cliente", cliente)
                .query((rs, i) -> new Cabecera(
                        rs.getObject("id", UUID.class), rs.getInt("numero"), rs.getObject("fecha", LocalDate.class),
                        rs.getString("estado"), rs.getString("motivo_anulacion"),
                        rs.getObject("establecimiento_id", UUID.class), rs.getString("finca"),
                        rs.getString("municipio"), rs.getString("estado_finca"), rs.getString("emisor"),
                        rs.getString("emisor_rif"), rs.getObject("contacto_id", UUID.class),
                        rs.getString("receptor_nombre"), rs.getString("receptor_rif"),
                        rs.getString("receptor_telefono"), rs.getString("receptor_direccion"),
                        rs.getBigDecimal("tasa_bcv"), rs.getBigDecimal("total_usd"), rs.getString("observacion"),
                        rs.getObject("creado_en", OffsetDateTime.class).toInstant()))
                .optional()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Nota de entrega no encontrada"));
        acceso.verificarLectura(c.est());

        BigDecimal tasa = c.tasa();
        List<LineaNotaDto> lineas = jdbc.sql("""
                SELECT linea, evento_id, origen, descripcion, cantidad, peso_kg, monto_usd
                FROM nota_entrega_item WHERE nota_id = :id AND cliente_id = :cliente ORDER BY linea
                """)
                .param("id", id).param("cliente", cliente)
                .query((rs, i) -> new LineaNotaDto(
                        rs.getInt("linea"), rs.getObject("evento_id", UUID.class),
                        TipoVenta.valueOf(rs.getString("origen")), rs.getString("descripcion"),
                        rs.getInt("cantidad"), rs.getBigDecimal("peso_kg"), rs.getBigDecimal("monto_usd"),
                        enBolivares(rs.getBigDecimal("monto_usd"), tasa)))
                .list();

        String ubicacion = String.join(", ", java.util.stream.Stream.of(c.municipio(), c.estadoFinca())
                .filter(s -> s != null && !s.isBlank()).toList());
        return new NotaEntregaDto(c.id(), numeroLegible(c.numero()), c.fecha(), c.estado(), c.motivo(), c.est(),
                c.finca(), ubicacion.isEmpty() ? null : ubicacion, c.emisor(), c.emisorRif(), c.contacto(),
                c.receptor(), c.rif(), c.telefono(), c.direccion(), tasa, c.total(), enBolivares(c.total(), tasa),
                c.obs(), lineas, c.creado());
    }

    // ------------------------------------------------------------------ auxiliares

    private boolean existe(UUID cliente, UUID id) {
        return jdbc.sql("SELECT count(*) FROM nota_entrega WHERE id = :id AND cliente_id = :cliente")
                .param("id", id).param("cliente", cliente).query(Long.class).single() > 0;
    }

    private static String nombre(VentaDto v) {
        return switch (v.tipo()) {
            case ANIMAL -> v.identificacion();
            case LOTE, HUEVOS -> "el lote " + v.identificacion();
        };
    }

    /** Texto de la línea impresa. */
    static String descripcion(VentaDto v) {
        String peso = v.pesoKg() == null ? "" : " · " + v.pesoKg().stripTrailingZeros().toPlainString() + " kg";
        return switch (v.tipo()) {
            case ANIMAL -> "Animal " + v.identificacion()
                    + (v.nombreAnimal() == null || v.nombreAnimal().isBlank() ? "" : " (" + v.nombreAnimal() + ")")
                    + peso;
            case LOTE -> "Lote " + v.identificacion() + ": " + v.cantidad()
                    + (v.cantidad() == 1 ? " animal" : " animales") + peso;
            case HUEVOS -> "Huevos del lote " + v.identificacion() + ": " + v.cantidad();
        };
    }

    private static BigDecimal enBolivares(BigDecimal usd, BigDecimal tasa) {
        return usd == null || tasa == null ? null : usd.multiply(tasa).setScale(2, RoundingMode.HALF_UP);
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    private static ResponseStatusException conflicto(String mensaje) {
        return new ResponseStatusException(HttpStatus.CONFLICT, mensaje);
    }
}
