package com.tuempresa.agro.produccion;

import java.time.LocalDate;
import java.time.Period;

/**
 * Categoría zootécnica de un bovino según la nomenclatura usada en Venezuela.
 * Se calcula al leer (depende de la edad, que cambia sin que ocurran eventos).
 *
 * <ul>
 *   <li>Becerro/a: lactante (no destetado y menor de 10 meses).</li>
 *   <li>Maute/Mauta: menor de 12 meses que ya no es becerro (destetado o con 10 meses o más).</li>
 *   <li>Novillo: macho de 12 a 24 meses. Novilla: hembra de 12 meses o más sin partos.</li>
 *   <li>Toro: macho de 24 meses o más. Vaca: hembra con al menos un parto.</li>
 * </ul>
 */
public enum CategoriaBovina {
    BECERRO("Becerro"), BECERRA("Becerra"),
    MAUTE("Maute"), MAUTA("Mauta"),
    NOVILLO("Novillo"), NOVILLA("Novilla"),
    TORO("Toro"), VACA("Vaca");

    private final String etiqueta;

    CategoriaBovina(String etiqueta) {
        this.etiqueta = etiqueta;
    }

    public String etiqueta() {
        return etiqueta;
    }

    /** @return la categoría, o null si no hay datos suficientes (macho sin fecha de nacimiento). */
    public static CategoriaBovina de(Animal.Sexo sexo, LocalDate nacimiento, boolean destetado, int partos,
                                     LocalDate hoy) {
        boolean hembra = sexo == Animal.Sexo.H;
        if (hembra && partos > 0) {
            return VACA;
        }
        if (nacimiento == null) {
            // Sin edad: una hembra sin partos se asume novilla; un macho no se puede inferir.
            return hembra ? NOVILLA : null;
        }
        int meses = (int) Period.between(nacimiento, hoy).toTotalMonths();
        if (!destetado && meses < 10) {
            return hembra ? BECERRA : BECERRO;
        }
        if (meses < 12) {
            return hembra ? MAUTA : MAUTE;
        }
        if (hembra) {
            return NOVILLA;
        }
        return meses < 24 ? NOVILLO : TORO;
    }
}
