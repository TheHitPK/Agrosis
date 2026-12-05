package com.tuempresa.agro.recursos;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.locationtech.jts.geom.Polygon;

/** Potrero de la finca. El polígono es WGS84 (SRID 4326); la superficie sale de él si existe. */
@Entity
@Table(name = "potrero")
public class Potrero {

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Column(nullable = false, length = 80)
    private String nombre;

    @Column(columnDefinition = "geometry(Polygon,4326)")
    private Polygon poligono;

    @Column(name = "superficie_ha", precision = 10, scale = 2)
    private BigDecimal superficieHa;

    @Column(length = 80)
    private String pasto;

    @Column(name = "descanso_objetivo_dias", nullable = false)
    private short descansoObjetivoDias = 30;

    @Column(nullable = false)
    private boolean activo = true;

    private String observacion;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    protected Potrero() {
    }

    public Potrero(UUID id, UUID clienteId, UUID establecimientoId) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
    }

    void actualizar(String nombre, Polygon poligono, BigDecimal superficieHa, String pasto,
                    short descansoObjetivoDias, String observacion) {
        this.nombre = nombre;
        this.poligono = poligono;
        this.superficieHa = superficieHa;
        this.pasto = pasto;
        this.descansoObjetivoDias = descansoObjetivoDias;
        this.observacion = observacion;
    }

    void setActivo(boolean activo) {
        this.activo = activo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public String getNombre() { return nombre; }
    public Polygon getPoligono() { return poligono; }
    public BigDecimal getSuperficieHa() { return superficieHa; }
    public String getPasto() { return pasto; }
    public short getDescansoObjetivoDias() { return descansoObjetivoDias; }
    public boolean isActivo() { return activo; }
    public String getObservacion() { return observacion; }
}
