package com.tuempresa.agro.archivos;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Metadatos de un archivo subido; los bytes están en {@link AlmacenArchivos}. Inmutable. */
@Entity
@Table(name = "archivo")
public class Archivo {

    public enum Proposito { FOTO_ANIMAL, FACTURA, FOTO_PESO, GUIA }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", updatable = false)
    private UUID establecimientoId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private Proposito proposito;

    @Column(name = "tipo_contenido", nullable = false, length = 60, updatable = false)
    private String tipoContenido;

    @Column(name = "tamano_bytes", nullable = false, updatable = false)
    private int tamanoBytes;

    @Column(nullable = false, length = 64, updatable = false)
    private String sha256;

    @Column(nullable = false, length = 200, updatable = false)
    private String clave;

    @Column(name = "clave_miniatura", length = 200, updatable = false)
    private String claveMiniatura;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn;

    @Column(name = "creado_por", updatable = false)
    private UUID creadoPor;

    protected Archivo() {
    }

    Archivo(UUID id, UUID clienteId, UUID establecimientoId, Proposito proposito, String tipoContenido,
            int tamanoBytes, String sha256, String clave, String claveMiniatura, UUID creadoPor) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.proposito = proposito;
        this.tipoContenido = tipoContenido;
        this.tamanoBytes = tamanoBytes;
        this.sha256 = sha256;
        this.clave = clave;
        this.claveMiniatura = claveMiniatura;
        this.creadoPor = creadoPor;
        this.creadoEn = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Proposito getProposito() { return proposito; }
    public String getTipoContenido() { return tipoContenido; }
    public int getTamanoBytes() { return tamanoBytes; }
    public String getSha256() { return sha256; }
    public String getClave() { return clave; }
    public String getClaveMiniatura() { return claveMiniatura; }
    public Instant getCreadoEn() { return creadoEn; }
    public UUID getCreadoPor() { return creadoPor; }
}
