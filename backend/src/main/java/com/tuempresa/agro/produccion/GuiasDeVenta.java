package com.tuempresa.agro.produccion;

import java.time.LocalDate;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/**
 * Enlace de una VENTA (de un animal o de un lote) con la guía de movilización
 * que la ampara. Lee la guía con SQL y no con el servicio de sanidad, que ya
 * depende de producción (así no hay ciclo).
 */
@Component
public class GuiasDeVenta {

    /** Clave en {@code datos} de la VENTA. */
    public static final String DATO_GUIA = "guiaId";
    /** Número legible de la guía (lo copia el backend si viene {@link #DATO_GUIA}). */
    public static final String DATO_NUMERO = "guiaMovilizacion";

    private final JdbcClient jdbc;

    public GuiasDeVenta(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * Si la cuenta exige guía en las ventas, la VENTA tiene que traer la guía
     * registrada ({@link #DATO_GUIA}) o su número escrito ({@link #DATO_NUMERO}).
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public void exigirSiCorresponde(UUID clienteId, java.util.Map<String, Object> datos) {
        Object guia = datos.get(DATO_GUIA);
        Object numero = datos.get(DATO_NUMERO);
        if (guia != null || (numero != null && !numero.toString().isBlank())) {
            return;
        }
        boolean exigir = jdbc.sql("SELECT exigir_guia_venta FROM cliente WHERE id = ?")
                .param(clienteId).query(Boolean.class).optional().orElse(false);
        if (exigir) {
            throw invalido("La cuenta exige la guía de movilización (SIGMAV) en las ventas: "
                    + "elige la guía registrada o escribe su número");
        }
    }

    private record Guia(String numero, UUID establecimientoId, String motivo, LocalDate emitida, LocalDate vence,
                        boolean anulada, Integer amparados) {
    }

    /**
     * Valida que la guía exista, sea de la finca, esté vigente el día de la
     * venta y ampare al animal (o la cantidad del lote). Devuelve su número.
     *
     * @param animalId el animal vendido, o null si es un lote
     * @param loteId   el lote, o null si es un animal
     * @param cantidad animales del lote vendidos (1 para un animal)
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public String validar(UUID clienteId, UUID establecimientoId, String guiaId, UUID animalId, UUID loteId,
                          int cantidad, LocalDate dia) {
        return validar(clienteId, establecimientoId, guiaId, animalId, loteId, cantidad, dia, false);
    }

    /**
     * Igual que {@link #validar}, para un TRASLADO entre fincas propias: ahí la
     * guía tiene que ser de motivo TRASLADO (y una de traslado no ampara una venta).
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public String validarTraslado(UUID clienteId, UUID establecimientoId, String guiaId, UUID animalId,
                                  LocalDate dia) {
        return validar(clienteId, establecimientoId, guiaId, animalId, null, 1, dia, true);
    }

    /** Traslado de un lote entero: la guía de TRASLADO tiene que amparar los {@code cantidad} animales. */
    @Transactional(propagation = Propagation.MANDATORY)
    public String validarTrasladoLote(UUID clienteId, UUID establecimientoId, String guiaId, UUID loteId,
                                      int cantidad, LocalDate dia) {
        return validar(clienteId, establecimientoId, guiaId, null, loteId, cantidad, dia, true);
    }

    private String validar(UUID clienteId, UUID establecimientoId, String guiaId, UUID animalId, UUID loteId,
                           int cantidad, LocalDate dia, boolean traslado) {
        UUID id;
        try {
            id = UUID.fromString(guiaId);
        } catch (IllegalArgumentException e) {
            throw invalido("Guía inválida");
        }
        Guia g = jdbc.sql("""
                        SELECT g.numero, g.establecimiento_id, g.motivo, g.emitida, g.vence, g.anulada,
                               (SELECT i.cantidad FROM guia_movilizacion_item i
                                WHERE i.guia_id = g.id AND i.cliente_id = g.cliente_id
                                  AND (i.animal_id = CAST(:animal AS uuid) OR i.lote_id = CAST(:lote AS uuid))) AS amparados
                        FROM guia_movilizacion g
                        WHERE g.id = :id AND g.cliente_id = :cliente""")
                .param("animal", animalId)
                .param("lote", loteId)
                .param("id", id)
                .param("cliente", clienteId)
                .query((rs, n) -> new Guia(rs.getString(1), rs.getObject(2, UUID.class), rs.getString(3),
                        rs.getObject(4, LocalDate.class), rs.getObject(5, LocalDate.class), rs.getBoolean(6),
                        (Integer) rs.getObject(7)))
                .optional()
                .filter(x -> x.establecimientoId().equals(establecimientoId))
                .orElseThrow(() -> invalido("La guía no existe en esta finca"));

        if (g.anulada()) {
            throw conflicto("La guía " + g.numero() + " está anulada");
        }
        if (traslado && !"TRASLADO".equals(g.motivo())) {
            throw invalido("La guía " + g.numero() + " no es de traslado");
        }
        if (!traslado && "TRASLADO".equals(g.motivo())) {
            throw invalido("La guía " + g.numero() + " es de traslado: no ampara una venta");
        }
        if (g.amparados() == null) {
            throw invalido(animalId != null
                    ? "El animal no está en la guía " + g.numero()
                    : "El lote no está en la guía " + g.numero());
        }
        if (dia.isBefore(g.emitida())) {
            throw invalido((traslado ? "El traslado" : "La venta") + " es anterior a la guía " + g.numero()
                    + " (emitida el " + g.emitida() + ")");
        }
        if (dia.isAfter(g.vence())) {
            throw conflicto("La guía " + g.numero() + " venció el " + g.vence());
        }
        if (loteId != null) {
            int vendidos = jdbc.sql("""
                            SELECT coalesce(sum(e.cantidad), 0) FROM evento_lote e
                            WHERE e.cliente_id = :cliente AND e.lote_id = :lote AND e.tipo IN ('VENTA', 'TRASLADO', 'DIVISION')
                              AND e.datos ->> 'guiaId' = :guia
                              AND NOT EXISTS (
                                  SELECT 1 FROM evento_lote an
                                  WHERE an.cliente_id = e.cliente_id AND an.lote_id = e.lote_id
                                    AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)""")
                    .param("cliente", clienteId)
                    .param("lote", loteId)
                    .param("guia", id.toString())
                    .query(Integer.class).single();
            if (vendidos + cantidad > g.amparados()) {
                throw conflicto("La guía " + g.numero() + " ampara " + g.amparados() + " animales de este lote"
                        + (vendidos > 0 ? " y ya se " + (traslado ? "movieron " : "vendieron ") + vendidos
                                : traslado ? " y el lote tiene " + cantidad : ""));
            }
        }
        return g.numero();
    }

    /**
     * Una venta respaldada por una nota de entrega vigente no se anula: primero
     * se anula la nota (si no, el papel entregado diría algo que ya no existe).
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public void verificarSinNotaDeEntrega(UUID clienteId, UUID eventoId) {
        jdbc.sql("""
                SELECT n.numero FROM nota_entrega_item i
                JOIN nota_entrega n ON n.id = i.nota_id AND n.cliente_id = i.cliente_id
                WHERE i.cliente_id = :cliente AND i.evento_id = :evento AND NOT i.anulada
                """)
                .param("cliente", clienteId).param("evento", eventoId)
                .query(Integer.class).optional()
                .ifPresent(n -> {
                    throw conflicto("La venta está en la nota de entrega NE-%06d: anula la nota primero".formatted(n));
                });
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    private static ResponseStatusException conflicto(String mensaje) {
        return new ResponseStatusException(HttpStatus.CONFLICT, mensaje);
    }
}
