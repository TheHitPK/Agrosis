package com.tuempresa.agro.sanidad;

import java.math.BigDecimal;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Producto del botiquín del cliente (vacuna, antiparasitario, antibiótico...). */
@Entity
@Table(name = "producto_sanitario")
public class ProductoSanitario {

    public enum Tipo { VACUNA, ANTIPARASITARIO, ANTIBIOTICO, ANTIINFLAMATORIO, VITAMINA, HORMONA, OTRO }

    public enum Unidad { ml, dosis, g, tableta }

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(nullable = false, length = 120)
    private String nombre;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Tipo tipo;

    @Column(name = "principio_activo", length = 120)
    private String principioActivo;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private Unidad unidad;

    @Column(name = "retiro_carne_dias", nullable = false)
    private short retiroCarneDias;

    @Column(name = "retiro_leche_dias", nullable = false)
    private short retiroLecheDias;

    /** Huevos de un lote de postura tratado (aves y patos). */
    @Column(name = "retiro_huevo_dias", nullable = false)
    private short retiroHuevoDias;

    @Column(name = "costo_unidad_usd", precision = 10, scale = 4)
    private BigDecimal costoUnidadUsd;

    @Column(nullable = false)
    private boolean activo = true;

    protected ProductoSanitario() {
    }

    public ProductoSanitario(UUID clienteId, String nombre, Tipo tipo, String principioActivo, Unidad unidad,
                             int retiroCarneDias, int retiroLecheDias, int retiroHuevoDias,
                             BigDecimal costoUnidadUsd) {
        this.clienteId = clienteId;
        this.nombre = nombre;
        this.tipo = tipo;
        this.principioActivo = principioActivo;
        this.unidad = unidad;
        this.retiroCarneDias = (short) retiroCarneDias;
        this.retiroLecheDias = (short) retiroLecheDias;
        this.retiroHuevoDias = (short) retiroHuevoDias;
        this.costoUnidadUsd = costoUnidadUsd;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public String getNombre() { return nombre; }
    public Tipo getTipo() { return tipo; }
    public String getPrincipioActivo() { return principioActivo; }
    public Unidad getUnidad() { return unidad; }
    public int getRetiroCarneDias() { return retiroCarneDias; }
    public int getRetiroLecheDias() { return retiroLecheDias; }
    public int getRetiroHuevoDias() { return retiroHuevoDias; }
    public BigDecimal getCostoUnidadUsd() { return costoUnidadUsd; }
    public boolean isActivo() { return activo; }
}
