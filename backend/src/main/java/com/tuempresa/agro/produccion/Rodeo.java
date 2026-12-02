package com.tuempresa.agro.produccion;

import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Grupo de manejo dentro de un establecimiento (cría, ceba, ordeño...). */
@Entity
@Table(name = "rodeo")
public class Rodeo {

    public enum Proposito { CRIA, LEVANTE, CEBA, LECHERIA, DOBLE_PROPOSITO, REPRODUCTORES }

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Column(name = "especie_id", nullable = false)
    private Short especieId;

    @Column(nullable = false, length = 100)
    private String nombre;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Proposito proposito;

    @Column(nullable = false)
    private boolean activo = true;

    protected Rodeo() {
    }

    public Rodeo(UUID clienteId, UUID establecimientoId, Short especieId, String nombre, Proposito proposito) {
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.especieId = especieId;
        this.nombre = nombre;
        this.proposito = proposito;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Short getEspecieId() { return especieId; }
    public String getNombre() { return nombre; }
    public Proposito getProposito() { return proposito; }
    public boolean isActivo() { return activo; }
}
