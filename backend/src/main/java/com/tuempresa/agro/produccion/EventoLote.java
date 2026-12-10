package com.tuempresa.agro.produccion;

import java.io.Serializable;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.IdClass;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

/**
 * Suceso de un lote. Inmutable como {@link EventoAnimal}: para corregir se
 * registra una {@link Tipo#ANULACION}.
 *
 * <p>{@code cantidad}: animales que entran o salen, huevos recogidos o tamaño
 * de la muestra pesada o huevos vendidos. {@code kg}: peso promedio por animal (INGRESO,
 * PESADA), alimento consumido (ALIMENTO) o peso total vendido (VENTA).
 */
@Entity
@Immutable
@Table(name = "evento_lote")
@IdClass(EventoLote.Pk.class)
public class EventoLote {

    public enum Tipo {
        INGRESO, MORTALIDAD, DESCARTE, VENTA, PESADA, ALIMENTO, PRODUCCION_HUEVOS,
        /** Huevos vendidos: cantidad = huevos; no saca animales. */
        VENTA_HUEVOS,
        VACUNACION, TRATAMIENTO, OBSERVACION, ANULACION,
        /** El lote entero pasa a otra finca propia (datos.destinoId); no saca animales. */
        TRASLADO,
        /** Parte de los animales pasa a un lote nuevo (datos.loteNuevoId), en esta finca o en otra. */
        DIVISION,
        /** Entran animales a un lote abierto (p. ej. la camada destetada de una cerda: datos.madreId). */
        INCORPORACION,
        /** Huevos puestos a incubar (cantidad); datos.metodo INCUBADORA o CLUECA. */
        INCUBACION,
        /** Nacimiento de una incubación (datos.incubacionId): cantidad = nacidos, que entran a un lote. */
        ECLOSION;

        /** Animales que salen del lote. */
        public boolean esSalida() {
            return this == MORTALIDAD || this == DESCARTE || this == VENTA || this == DIVISION;
        }

        public boolean aplicaProducto() {
            return this == VACUNACION || this == TRATAMIENTO;
        }
    }

    public record Pk(UUID id, Instant fecha) implements Serializable {
    }

    @Id
    private UUID id;

    @Id
    private Instant fecha;

    @Column(name = "lote_id", nullable = false)
    private UUID loteId;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Tipo tipo;

    private Integer cantidad;

    @Column(precision = 12, scale = 3)
    private BigDecimal kg;

    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false, columnDefinition = "jsonb")
    private Map<String, Object> datos = new HashMap<>();

    @Column(columnDefinition = "text")
    private String observacion;

    @Column(name = "usuario_id")
    private UUID usuarioId;

    @Column(nullable = false)
    private boolean sincronizado = true;

    @Column(name = "registrado_en", nullable = false)
    private Instant registradoEn;

    protected EventoLote() {
    }

    public EventoLote(UUID id, Instant fecha, Lote lote, Tipo tipo, Integer cantidad, BigDecimal kg,
                      Map<String, Object> datos, String observacion, UUID usuarioId) {
        this.id = id != null ? id : UUID.randomUUID();
        // La BD guarda microsegundos y redondea: truncar evita que el evento leído
        // quede un instante después que el mismo en memoria (y se desordene la historia).
        this.fecha = fecha.truncatedTo(java.time.temporal.ChronoUnit.MICROS);
        this.loteId = lote.getId();
        this.clienteId = lote.getClienteId();
        this.establecimientoId = lote.getEstablecimientoId();
        this.tipo = tipo;
        this.cantidad = cantidad;
        this.kg = kg == null ? null : kg.setScale(3, RoundingMode.HALF_UP);
        this.datos = datos != null ? new HashMap<>(datos) : new HashMap<>();
        this.observacion = observacion;
        this.usuarioId = usuarioId;
        this.registradoEn = Instant.now().truncatedTo(java.time.temporal.ChronoUnit.MICROS);
    }

    public UUID getId() { return id; }
    public Instant getFecha() { return fecha; }
    public UUID getLoteId() { return loteId; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Tipo getTipo() { return tipo; }
    public Integer getCantidad() { return cantidad; }
    public BigDecimal getKg() { return kg; }
    public Map<String, Object> getDatos() { return datos; }
    public String getObservacion() { return observacion; }
    public UUID getUsuarioId() { return usuarioId; }
    public Instant getRegistradoEn() { return registradoEn; }

    public String dato(String clave) {
        Object v = datos.get(clave);
        return v == null ? null : v.toString();
    }
}
