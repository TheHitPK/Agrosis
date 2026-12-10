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
 * Suceso en la vida de un animal. Inmutable: se inserta y nunca se modifica
 * (la BD además le niega UPDATE/DELETE al rol de la app). Para corregir un
 * error se registra un evento {@link Tipo#ANULACION} que apunta al original.
 */
@Entity
@Immutable
@Table(name = "evento_animal")
@IdClass(EventoAnimal.Pk.class)
public class EventoAnimal {

    public enum Tipo {
        NACIMIENTO, INGRESO, PESADA, SERVICIO, DIAGNOSTICO_PRENEZ, PARTO, DESTETE,
        CAMBIO_RODEO, VENTA, MUERTE, OBSERVACION, ANULACION,
        // Sanidad (fase 4)
        VACUNACION, DESPARASITACION, TRATAMIENTO, REVISION,
        /** Paso a otra finca del mismo cliente ({@code datos.destinoId}); se guarda con la finca de origen. */
        TRASLADO,
        /**
         * Destete de la camada de una cerda ({@code datos.destetados}): los lechones
         * pasan a un lote (nuevo o existente) o se venden al destete.
         */
        DESTETE_CAMADA;

        /**
         * Aplicación de un producto: se registra por sanidad.AplicacionSanitariaService,
         * que toma del catálogo el nombre, los días de retiro y el costo.
         */
        public boolean aplicaProducto() {
            return this == VACUNACION || this == DESPARASITACION || this == TRATAMIENTO;
        }

        /** Eventos que solo aplican a hembras. */
        public boolean soloHembras() {
            return this == SERVICIO || this == DIAGNOSTICO_PRENEZ || this == PARTO || this == DESTETE_CAMADA;
        }

        /** Eventos que crea el sistema en el alta, no el usuario directamente. */
        public boolean deAlta() {
            return this == NACIMIENTO || this == INGRESO;
        }
    }

    /** PK compuesta: TimescaleDB exige incluir la columna de partición. */
    public record Pk(UUID id, Instant fecha) implements Serializable {
    }

    @Id
    private UUID id;

    @Id
    private Instant fecha;

    @Column(name = "animal_id", nullable = false)
    private UUID animalId;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Tipo tipo;

    @Column(name = "peso_kg", precision = 7, scale = 2)
    private BigDecimal pesoKg;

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

    protected EventoAnimal() {
    }

    public EventoAnimal(UUID id, Instant fecha, Animal animal, Tipo tipo, BigDecimal pesoKg,
                        Map<String, Object> datos, String observacion, UUID usuarioId) {
        this.id = id != null ? id : UUID.randomUUID();
        // La BD guarda microsegundos y redondea: truncar evita que el evento leído
        // quede un instante después que el mismo en memoria (y se desordene la historia).
        this.fecha = fecha.truncatedTo(java.time.temporal.ChronoUnit.MICROS);
        this.animalId = animal.getId();
        this.clienteId = animal.getClienteId();
        this.establecimientoId = animal.getEstablecimientoId();
        this.tipo = tipo;
        // Misma escala que la columna numeric(7,2): la API responde igual venga de memoria o de la BD.
        this.pesoKg = pesoKg == null ? null : pesoKg.setScale(2, RoundingMode.HALF_UP);
        this.datos = datos != null ? new HashMap<>(datos) : new HashMap<>();
        this.observacion = observacion;
        this.usuarioId = usuarioId;
        this.registradoEn = Instant.now().truncatedTo(java.time.temporal.ChronoUnit.MICROS);
    }

    public UUID getId() { return id; }
    public Instant getFecha() { return fecha; }
    public UUID getAnimalId() { return animalId; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Tipo getTipo() { return tipo; }
    public BigDecimal getPesoKg() { return pesoKg; }
    public Map<String, Object> getDatos() { return datos; }
    public String getObservacion() { return observacion; }
    public UUID getUsuarioId() { return usuarioId; }
    public Instant getRegistradoEn() { return registradoEn; }

    /** Lee un valor de {@code datos} como texto (o null). */
    public String dato(String clave) {
        Object v = datos.get(clave);
        return v == null ? null : v.toString();
    }
}
