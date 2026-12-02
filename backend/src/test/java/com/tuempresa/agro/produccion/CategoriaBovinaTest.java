package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.LocalDate;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class CategoriaBovinaTest {

    private static final LocalDate HOY = LocalDate.of(2026, 12, 1);

    @ParameterizedTest(name = "{0}, {1} meses, destetado={2}, partos={3} -> {4}")
    @CsvSource({
            "M, 3,  false, 0, BECERRO",
            "H, 3,  false, 0, BECERRA",
            "M, 8,  true,  0, MAUTE",       // destetado antes de los 10 meses
            "H, 10, false, 0, MAUTA",       // sin destete registrado, pero ya con 10 meses
            "M, 18, true,  0, NOVILLO",
            "M, 30, true,  0, TORO",
            "H, 20, true,  0, NOVILLA",
            "H, 30, true,  2, VACA",
    })
    void categoriaSegunSexoEdadYEventos(Animal.Sexo sexo, int meses, boolean destetado, int partos,
                                        CategoriaBovina esperada) {
        assertThat(CategoriaBovina.de(sexo, HOY.minusMonths(meses), destetado, partos, HOY)).isEqualTo(esperada);
    }

    @ParameterizedTest
    @CsvSource({"H, 0, NOVILLA", "H, 1, VACA"})
    void sinFechaDeNacimientoLaHembraSeInfierePorPartos(Animal.Sexo sexo, int partos, CategoriaBovina esperada) {
        assertThat(CategoriaBovina.de(sexo, null, false, partos, HOY)).isEqualTo(esperada);
    }
}
