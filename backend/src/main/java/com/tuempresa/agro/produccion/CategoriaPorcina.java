package com.tuempresa.agro.produccion;

import java.time.LocalDate;
import java.time.Period;

/**
 * Categoría de un cerdo manejado como individuo (en la práctica, el pie de
 * cría: cerdas y verracos; los de levante y engorde van por lote). Se calcula
 * al leer, como la bovina.
 *
 * <ul>
 *   <li>Lechón/Lechona: lactante (sin destetar y menor de 2 meses).</li>
 *   <li>Levante: destetado y menor de 6 meses.</li>
 *   <li>Primeriza: hembra de 6 meses o más que no ha parido.</li>
 *   <li>Cerda: hembra con al menos un parto.</li>
 *   <li>Verraco: macho de 6 meses o más.</li>
 * </ul>
 */
public enum CategoriaPorcina {
    LECHON("Lechón"), LECHONA("Lechona"), LEVANTE("Levante"), PRIMERIZA("Primeriza"), CERDA("Cerda"),
    VERRACO("Verraco");

    private final String etiqueta;

    CategoriaPorcina(String etiqueta) {
        this.etiqueta = etiqueta;
    }

    public String etiqueta() {
        return etiqueta;
    }

    public static CategoriaPorcina de(Animal.Sexo sexo, LocalDate nacimiento, boolean destetado, int partos,
                                      LocalDate hoy) {
        boolean hembra = sexo == Animal.Sexo.H;
        if (hembra && partos > 0) {
            return CERDA;
        }
        if (nacimiento == null) {
            // Sin edad: un cerdo llevado como individuo es pie de cría.
            return hembra ? PRIMERIZA : VERRACO;
        }
        int meses = (int) Period.between(nacimiento, hoy).toTotalMonths();
        if (!destetado && meses < 2) {
            return hembra ? LECHONA : LECHON;
        }
        if (meses < 6) {
            return LEVANTE;
        }
        return hembra ? PRIMERIZA : VERRACO;
    }
}
