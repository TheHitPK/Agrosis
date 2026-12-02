package com.tuempresa.agro.produccion;

import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Raza. {@code clienteId == null} indica raza del catálogo global. */
@Entity
@Table(name = "raza")
public class Raza {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    @Column(name = "especie_id", nullable = false)
    private Short especieId;

    @Column(name = "cliente_id")
    private UUID clienteId;

    @Column(nullable = false, length = 80)
    private String nombre;

    protected Raza() {
    }

    public Integer getId() { return id; }
    public Short getEspecieId() { return especieId; }
    public UUID getClienteId() { return clienteId; }
    public String getNombre() { return nombre; }
}
