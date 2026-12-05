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

/** Alquiler tomado (la finca paga) o dado (la finca cobra). Lo devengado se calcula al leer. */
@Entity
@Table(name = "alquiler")
public class Alquiler {

    public enum Sentido { TOMADO, DADO }

    public enum Objeto { MAQUINARIA, POTRERO, PASTAJE, TIERRA, INSTALACION, OTRO }

    /** DIA y MES se devengan solos desde el inicio; HORA y HECTAREA, con los cargos; FIJO, una vez. */
    public enum Modalidad { DIA, MES, HORA, HECTAREA, FIJO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 7, updatable = false)
    private Sentido sentido;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 11, updatable = false)
    private Objeto objeto;

    @Column(name = "activo_id", updatable = false)
    private UUID activoId;

    @Column(name = "potrero_id", updatable = false)
    private UUID potreroId;

    @Column(name = "contacto_id", nullable = false, updatable = false)
    private UUID contactoId;

    @Column(nullable = false, length = 200, updatable = false)
    private String descripcion;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 8, updatable = false)
    private Modalidad modalidad;

    @Column(name = "tarifa_usd", nullable = false, updatable = false)
    private BigDecimal tarifaUsd;

    @Column(nullable = false, updatable = false)
    private BigDecimal cantidad;

    @Column(nullable = false, updatable = false)
    private LocalDate inicio;

    private LocalDate fin;

    @Column(updatable = false)
    private String observacion;

    @Column(nullable = false)
    private boolean anulado;

    @Column(name = "motivo_anulacion")
    private String motivoAnulacion;

    @Column(name = "usuario_id", updatable = false)
    private UUID usuarioId;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    protected Alquiler() {
    }

    public Alquiler(UUID id, UUID clienteId, UUID establecimientoId, Sentido sentido, Objeto objeto, UUID activoId,
                    UUID potreroId, UUID contactoId, String descripcion, Modalidad modalidad, BigDecimal tarifaUsd,
                    BigDecimal cantidad, LocalDate inicio, LocalDate fin, String observacion, UUID usuarioId) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.sentido = sentido;
        this.objeto = objeto;
        this.activoId = activoId;
        this.potreroId = potreroId;
        this.contactoId = contactoId;
        this.descripcion = descripcion;
        this.modalidad = modalidad;
        this.tarifaUsd = tarifaUsd;
        this.cantidad = cantidad;
        this.inicio = inicio;
        this.fin = fin;
        this.observacion = observacion;
        this.usuarioId = usuarioId;
    }

    void terminar(LocalDate fin) {
        this.fin = fin;
    }

    void anular(String motivo) {
        this.anulado = true;
        this.motivoAnulacion = motivo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Sentido getSentido() { return sentido; }
    public Objeto getObjeto() { return objeto; }
    public UUID getActivoId() { return activoId; }
    public UUID getPotreroId() { return potreroId; }
    public UUID getContactoId() { return contactoId; }
    public String getDescripcion() { return descripcion; }
    public Modalidad getModalidad() { return modalidad; }
    public BigDecimal getTarifaUsd() { return tarifaUsd; }
    public BigDecimal getCantidad() { return cantidad; }
    public LocalDate getInicio() { return inicio; }
    public LocalDate getFin() { return fin; }
    public String getObservacion() { return observacion; }
    public boolean isAnulado() { return anulado; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
}
