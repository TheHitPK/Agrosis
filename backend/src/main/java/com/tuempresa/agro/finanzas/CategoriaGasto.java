package com.tuempresa.agro.finanzas;

/** Categoría de cada línea de un comprobante de compra. */
public enum CategoriaGasto {
    MEDICAMENTOS("Medicamentos"),
    VETERINARIO("Servicio veterinario"),
    ALIMENTO("Alimento y suplementos"),
    MANO_DE_OBRA("Mano de obra"),
    COMBUSTIBLE("Combustible"),
    MANTENIMIENTO("Mantenimiento y reparaciones"),
    SERVICIOS("Servicios (luz, agua, internet)"),
    TRANSPORTE("Transporte y fletes"),
    COMPRA_ANIMALES("Compra de animales"),
    IMPUESTOS("Impuestos y tasas"),
    OTROS("Otros");

    private final String etiqueta;

    CategoriaGasto(String etiqueta) {
        this.etiqueta = etiqueta;
    }

    public String etiqueta() {
        return etiqueta;
    }
}
