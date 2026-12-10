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
    public static final short PORCINO = 2;
    public static final short CAPRINO = 3;
    public static final short OVINO = 4;

    /** Días de gestación de referencia para calcular el parto probable (null = no aplica). */
    public static Integer diasGestacion(short especieId) {
        return switch (especieId) {
            case BOVINO -> 283;
            case PORCINO -> 114;
            case CAPRINO -> 150;
            case OVINO -> 147;
            default -> null;
        };
    }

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
