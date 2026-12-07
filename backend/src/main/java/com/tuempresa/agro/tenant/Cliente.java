package com.tuempresa.agro.tenant;

import java.time.OffsetDateTime;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Tenant: productor o gestor que administra uno o varios establecimientos. */
@Entity
@Table(name = "cliente")
public class Cliente {

    public enum Tipo { PRODUCTOR, GESTOR }

    /** Asignado por la aplicación: hace falta conocerlo antes de insertar para fijar el tenant (RLS). */
    @Id
    private UUID id;

    @Column(nullable = false, length = 200)
    private String nombre;

    @Column(length = 12)
    private String rif;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Tipo tipo;

    @Column(nullable = false)
    private boolean activo = true;

    @Column(name = "creado_en", nullable = false, insertable = false, updatable = false)
    private OffsetDateTime creadoEn;

    /** Toda venta de animales o de un lote necesita la guía SIGMAV. */
    @Column(name = "exigir_guia_venta", nullable = false)
    private boolean exigirGuiaVenta;

    protected Cliente() {
    }

    public Cliente(UUID id, String nombre, String rif, Tipo tipo) {
        this.id = id;
        this.nombre = nombre;
        this.rif = rif;
        this.tipo = tipo;
    }

    public UUID getId() { return id; }
    public String getNombre() { return nombre; }
    public String getRif() { return rif; }
    public Tipo getTipo() { return tipo; }
    public boolean isActivo() { return activo; }
    public OffsetDateTime getCreadoEn() { return creadoEn; }
    public boolean isExigirGuiaVenta() { return exigirGuiaVenta; }

    public void setExigirGuiaVenta(boolean exigir) {
        this.exigirGuiaVenta = exigir;
    }
}
