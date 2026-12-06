package com.tuempresa.agro.finanzas;

/**
 * A qué se imputa una línea de gasto dentro de su finca. Sin destino, la línea
 * es un gasto de la finca (y en el costo por animal se reparte entre todo el hato).
 */
public enum Destino {
    RODEO("rodeo", "rodeo_id", "nombre"),
    ANIMAL("animal", "animal_id", "identificacion || coalesce(' · ' || nombre, '')"),
    LOTE("lote", "lote_id", "codigo"),
    ACTIVO("activo", "activo_id", "nombre");

    /** Tabla del destino (constante, nunca viene del usuario). */
    final String tabla;
    /** Columna en item_comprobante. */
    final String columna;
    /** Expresión SQL del nombre a mostrar. */
    final String nombre;

    Destino(String tabla, String columna, String nombre) {
        this.tabla = tabla;
        this.columna = columna;
        this.nombre = nombre;
    }
}
