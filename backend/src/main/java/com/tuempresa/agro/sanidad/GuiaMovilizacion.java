package com.tuempresa.agro.sanidad;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

/**
 * Guía de movilización tramitada en SIGMAV (INSAI). Se registra con el número
 * que dio SIGMAV; lo que ampara no cambia. Se anula, nunca se borra.
 */
@Entity
@Table(name = "guia_movilizacion")
public class GuiaMovilizacion {

    public enum Motivo { VENTA, TRASLADO, BENEFICIO, FERIA, OTRO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Column(nullable = false, updatable = false)
    private String numero;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, updatable = false)
    private Motivo motivo;

    @Column(nullable = false, updatable = false)
    private LocalDate emitida;

    @Column(nullable = false, updatable = false)
    private LocalDate vence;

    @Column(nullable = false, updatable = false)
    private String destino;

    @Column(name = "destino_rif", updatable = false)
    private String destinoRif;

    @Column(name = "destino_ubicacion", updatable = false)
    private String destinoUbicacion;

    @Column(updatable = false)
    private String transportista;

    @Column(updatable = false)
    private String placa;

    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false, updatable = false)
    private List<Map<String, Object>> certificados;

    @Column(name = "documento_id")
    private UUID documentoId;

    @Column(updatable = false)
    private String observacion;

    @Column(nullable = false)
    private boolean anulada;

    @Column(name = "motivo_anulacion")
    private String motivoAnulacion;

    @Column(name = "usuario_id", updatable = false)
    private UUID usuarioId;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    protected GuiaMovilizacion() {
    }

    GuiaMovilizacion(UUID id, UUID clienteId, UUID establecimientoId, String numero, Motivo motivo, LocalDate emitida,
                     LocalDate vence, String destino, String destinoRif, String destinoUbicacion,
                     String transportista, String placa, List<Map<String, Object>> certificados, String observacion,
                     UUID usuarioId) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.numero = numero;
        this.motivo = motivo;
        this.emitida = emitida;
        this.vence = vence;
        this.destino = destino;
        this.destinoRif = destinoRif;
        this.destinoUbicacion = destinoUbicacion;
        this.transportista = transportista;
        this.placa = placa;
        this.certificados = certificados;
        this.observacion = observacion;
        this.usuarioId = usuarioId;
    }

    void anular(String motivo) {
        this.anulada = true;
        this.motivoAnulacion = motivo;
    }

    void adjuntarDocumento(UUID archivoId) {
        this.documentoId = archivoId;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public String getNumero() { return numero; }
    public Motivo getMotivo() { return motivo; }
    public LocalDate getEmitida() { return emitida; }
    public LocalDate getVence() { return vence; }
    public String getDestino() { return destino; }
    public String getDestinoRif() { return destinoRif; }
    public String getDestinoUbicacion() { return destinoUbicacion; }
    public String getTransportista() { return transportista; }
    public String getPlaca() { return placa; }
    public List<Map<String, Object>> getCertificados() { return certificados; }
    public UUID getDocumentoId() { return documentoId; }
    public String getObservacion() { return observacion; }
    public boolean isAnulada() { return anulada; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
    public Instant getCreadoEn() { return creadoEn; }
}
