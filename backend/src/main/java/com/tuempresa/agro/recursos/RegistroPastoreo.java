package com.tuempresa.agro.recursos;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Estadía de un rodeo o de un lote en un potrero. Salida null = sigue ahí. */
@Entity
@Table(name = "registro_pastoreo")
public class RegistroPastoreo {

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Column(name = "potrero_id", nullable = false, updatable = false)
    private UUID potreroId;

    /** Rodeo o lote: uno de los dos. */
    @Column(name = "rodeo_id", updatable = false)
    private UUID rodeoId;

    @Column(name = "lote_id", updatable = false)
    private UUID loteId;

    @Column(nullable = false, updatable = false)
    private Instant entrada;

    private Instant salida;

    @Column(nullable = false, updatable = false)
    private int cabezas;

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

    protected RegistroPastoreo() {
    }

    public RegistroPastoreo(UUID id, UUID clienteId, UUID establecimientoId, UUID potreroId, UUID rodeoId,
                            UUID loteId, Instant entrada, int cabezas, String observacion, UUID usuarioId) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.potreroId = potreroId;
        this.rodeoId = rodeoId;
        this.loteId = loteId;
        this.entrada = entrada;
        this.cabezas = cabezas;
        this.observacion = observacion;
        this.usuarioId = usuarioId;
    }

    void cerrar(Instant salida) {
        this.salida = salida;
    }

    void reabrir() {
        this.salida = null;
    }

    void anular(String motivo) {
        this.anulado = true;
        this.motivoAnulacion = motivo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public UUID getPotreroId() { return potreroId; }
    public UUID getRodeoId() { return rodeoId; }
    public UUID getLoteId() { return loteId; }
    /** El rodeo o el lote que pastorea. */
    public UUID getGrupoId() { return rodeoId != null ? rodeoId : loteId; }
    public Instant getEntrada() { return entrada; }
    public Instant getSalida() { return salida; }
    public int getCabezas() { return cabezas; }
    public String getObservacion() { return observacion; }
    public boolean isAnulado() { return anulado; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
}
