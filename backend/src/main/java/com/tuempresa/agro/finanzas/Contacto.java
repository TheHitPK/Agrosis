package com.tuempresa.agro.finanzas;

import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Proveedor o cliente comercial (no confundir con el cliente/tenant del SaaS). */
@Entity
@Table(name = "contacto")
public class Contacto {

    public enum Tipo { PROVEEDOR, CLIENTE, AMBOS }

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private Tipo tipo;

    @Column(nullable = false, length = 200)
    private String nombre;

    @Column(length = 12)
    private String rif;

    @Column(length = 30)
    private String telefono;

    @Column(length = 254)
    private String email;

    @Column(nullable = false)
    private boolean activo = true;

    protected Contacto() {
    }

    public Contacto(UUID clienteId, Tipo tipo, String nombre, String rif, String telefono, String email) {
        this.clienteId = clienteId;
        this.tipo = tipo;
        this.nombre = nombre;
        this.rif = rif;
        this.telefono = telefono;
        this.email = email;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public Tipo getTipo() { return tipo; }
    public String getNombre() { return nombre; }
    public String getRif() { return rif; }
    public String getTelefono() { return telefono; }
    public String getEmail() { return email; }
    public boolean isActivo() { return activo; }
}
