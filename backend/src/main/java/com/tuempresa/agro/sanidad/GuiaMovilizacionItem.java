package com.tuempresa.agro.sanidad;

import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;

/** Un animal (cantidad 1) o parte de un lote amparados por una guía. */
@Entity
@Immutable
@Table(name = "guia_movilizacion_item")
public class GuiaMovilizacionItem {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(name = "guia_id", nullable = false)
    private UUID guiaId;

    @Column(name = "animal_id")
    private UUID animalId;

    @Column(name = "lote_id")
    private UUID loteId;

    @Column(nullable = false)
    private int cantidad;

    protected GuiaMovilizacionItem() {
    }

    GuiaMovilizacionItem(UUID clienteId, UUID guiaId, UUID animalId, UUID loteId, int cantidad) {
        this.clienteId = clienteId;
        this.guiaId = guiaId;
        this.animalId = animalId;
        this.loteId = loteId;
        this.cantidad = cantidad;
    }

    public UUID getGuiaId() { return guiaId; }
    public UUID getAnimalId() { return animalId; }
    public UUID getLoteId() { return loteId; }
    public int getCantidad() { return cantidad; }
}
