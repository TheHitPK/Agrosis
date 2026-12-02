package com.tuempresa.agro.establecimiento;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

import org.locationtech.jts.geom.Point;

/** Finca. Un cliente puede administrar varias. */
@Entity
@Table(name = "establecimiento")
public class Establecimiento {

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(nullable = false, length = 200)
    private String nombre;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "tipo_bioma_id")
    private TipoBioma tipoBioma;

    @Column(length = 60)
    private String estado;

    @Column(length = 100)
    private String municipio;

    @Column(name = "superficie_ha", precision = 12, scale = 2)
    private BigDecimal superficieHa;

    /** Punto WGS84 (SRID 4326). Hibernate Spatial mapea JTS <-> PostGIS. */
    @Column(columnDefinition = "geometry(Point,4326)")
    private Point ubicacion;

    @Column(name = "codigo_runsai", length = 40)
    private String codigoRunsai;

    @Column(nullable = false)
    private boolean activo = true;

    @Column(name = "creado_en", nullable = false, insertable = false, updatable = false)
    private OffsetDateTime creadoEn;

    protected Establecimiento() {
    }

    public Establecimiento(UUID clienteId, String nombre) {
        this.clienteId = clienteId;
        this.nombre = nombre;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public String getNombre() { return nombre; }
    public TipoBioma getTipoBioma() { return tipoBioma; }
    public String getEstado() { return estado; }
    public String getMunicipio() { return municipio; }
    public BigDecimal getSuperficieHa() { return superficieHa; }
    public Point getUbicacion() { return ubicacion; }
    public String getCodigoRunsai() { return codigoRunsai; }
    public boolean isActivo() { return activo; }

    public void setTipoBioma(TipoBioma tipoBioma) { this.tipoBioma = tipoBioma; }
    public void setEstado(String estado) { this.estado = estado; }
    public void setMunicipio(String municipio) { this.municipio = municipio; }
    public void setSuperficieHa(BigDecimal superficieHa) { this.superficieHa = superficieHa; }
    public void setUbicacion(Point ubicacion) { this.ubicacion = ubicacion; }
    public void setCodigoRunsai(String codigoRunsai) { this.codigoRunsai = codigoRunsai; }
}
