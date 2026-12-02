package com.tuempresa.agro.produccion;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Catálogo global de especies. Define si se manejan por animal, por lote o ambos. */
@Entity
@Table(name = "especie")
public class Especie {

    public static final short BOVINO = 1;

    @Id
    private Short id;

    @Column(nullable = false, length = 30)
    private String codigo;

    @Column(nullable = false, length = 60)
    private String nombre;

    @Column(name = "manejo_individual", nullable = false)
    private boolean manejoIndividual;

    @Column(name = "manejo_lote", nullable = false)
    private boolean manejoLote;

    protected Especie() {
    }

    public Short getId() { return id; }
    public String getCodigo() { return codigo; }
    public String getNombre() { return nombre; }
    public boolean isManejoIndividual() { return manejoIndividual; }
    public boolean isManejoLote() { return manejoLote; }
}
