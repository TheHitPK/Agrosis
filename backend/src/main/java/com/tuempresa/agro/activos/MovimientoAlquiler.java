package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Cargo (trabajo hecho o extra) o pago de un alquiler. Inmutable salvo la anulación. */
@Entity
@Table(name = "movimiento_alquiler")
public class MovimientoAlquiler {

    public enum Tipo { CARGO, PAGO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "alquiler_id", nullable = false, updatable = false)
    private UUID alquilerId;

    @Column(nullable = false, updatable = false)
    private LocalDate fecha;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 5, updatable = false)
    private Tipo tipo;

    @Column(updatable = false)
    private BigDecimal cantidad;

    @Column(name = "monto_usd", nullable = false, updatable = false)
    private BigDecimal montoUsd;

    @Column(updatable = false)
    private String referencia;

    @Column(updatable = false)
    private String observacion;

    @Column(nullable = false)
    private boolean anulado;

    @Column(name = "motivo_anulacion")
    private String motivoAnulacion;

    @Column(name = "usuario_id", updatable = false)
    private UUID usuarioId;

    @Column(name = "registrado_en", nullable = false, updatable = false)
    private Instant registradoEn = Instant.now();

    protected MovimientoAlquiler() {
    }

    public MovimientoAlquiler(UUID id, UUID clienteId, UUID alquilerId, LocalDate fecha, Tipo tipo,
                              BigDecimal cantidad, BigDecimal montoUsd, String referencia, String observacion,
                              UUID usuarioId) {
        this.id = id;
        this.clienteId = clienteId;
        this.alquilerId = alquilerId;
        this.fecha = fecha;
        this.tipo = tipo;
        this.cantidad = cantidad;
        this.montoUsd = montoUsd;
        this.referencia = referencia;
        this.observacion = observacion;
        this.usuarioId = usuarioId;
    }

    void anular(String motivo) {
        this.anulado = true;
        this.motivoAnulacion = motivo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getAlquilerId() { return alquilerId; }
    public LocalDate getFecha() { return fecha; }
    public Tipo getTipo() { return tipo; }
    public BigDecimal getCantidad() { return cantidad; }
    public BigDecimal getMontoUsd() { return montoUsd; }
    public String getReferencia() { return referencia; }
    public String getObservacion() { return observacion; }
    public boolean isAnulado() { return anulado; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
}
