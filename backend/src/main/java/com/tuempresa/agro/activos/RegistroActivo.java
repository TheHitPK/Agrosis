package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Una entrada de la bitácora del activo. Inmutable salvo la anulación. */
@Entity
@Table(name = "registro_activo")
public class RegistroActivo {

    /** TRASLADO lo escribe solo {@code ActivoService.trasladar} (no entra por la bitácora). */
    public enum Tipo { USO, COMBUSTIBLE, MANTENIMIENTO, FALLA, REPARACION, TRASLADO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "activo_id", nullable = false, updatable = false)
    private UUID activoId;

    @Column(nullable = false, updatable = false)
    private Instant fecha;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 13, updatable = false)
    private Tipo tipo;

    @Column(updatable = false)
    private BigDecimal lectura;

    @Column(updatable = false)
    private BigDecimal litros;

    @Column(updatable = false)
    private String descripcion;

    @Column(nullable = false)
    private boolean anulado;

    @Column(name = "motivo_anulacion")
    private String motivoAnulacion;

    @Column(name = "usuario_id", updatable = false)
    private UUID usuarioId;

    @Column(name = "registrado_en", nullable = false, updatable = false)
    private Instant registradoEn = Instant.now();

    protected RegistroActivo() {
    }

    public RegistroActivo(UUID id, UUID clienteId, UUID activoId, Instant fecha, Tipo tipo, BigDecimal lectura,
                          BigDecimal litros, String descripcion, UUID usuarioId) {
        this.id = id;
        this.clienteId = clienteId;
        this.activoId = activoId;
        this.fecha = fecha;
        this.tipo = tipo;
        this.lectura = lectura;
        this.litros = litros;
        this.descripcion = descripcion;
        this.usuarioId = usuarioId;
    }

    void anular(String motivo) {
        this.anulado = true;
        this.motivoAnulacion = motivo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getActivoId() { return activoId; }
    public Instant getFecha() { return fecha; }
    public Tipo getTipo() { return tipo; }
    public BigDecimal getLectura() { return lectura; }
    public BigDecimal getLitros() { return litros; }
    public String getDescripcion() { return descripcion; }
    public boolean isAnulado() { return anulado; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
}
