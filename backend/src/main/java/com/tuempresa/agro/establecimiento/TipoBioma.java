package com.tuempresa.agro.establecimiento;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Catálogo global (sin cliente_id): biomas/zonas agroecológicas de Venezuela. */
@Entity
@Table(name = "tipo_bioma")
public class TipoBioma {

    @Id
    private Short id;

    @Column(nullable = false, length = 40)
    private String codigo;

    @Column(nullable = false, length = 100)
    private String nombre;

    protected TipoBioma() {
    }

    public Short getId() { return id; }
    public String getCodigo() { return codigo; }
    public String getNombre() { return nombre; }
}
