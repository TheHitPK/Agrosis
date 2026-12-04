package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

import java.util.ArrayList;
import java.util.List;

import org.junit.jupiter.api.Test;

import com.tuempresa.agro.produccion.CalibracionPeso.Par;

class CalibracionPesoTest {

    @Test
    void sinParesDejaLaFormulaConVeintePorCiento() {
        var r = CalibracionPeso.aplicar(500, List.of());
        assertThat(r.pesoKg()).isEqualTo(500);
        assertThat(r.minKg()).isEqualTo(400);
        assertThat(r.maxKg()).isEqualTo(600);
        assertThat(r.pares()).isZero();
    }

    @Test
    void conPocosParesUsaLaMedianaDeLaRazon() {
        // La fórmula sale 10 % baja (y un par atípico que la mediana ignora).
        var pares = List.of(new Par(400, 440), new Par(300, 330), new Par(500, 550), new Par(450, 900));
        var r = CalibracionPeso.aplicar(600, pares);
        assertThat(r.pesoKg()).isCloseTo(660, within(0.01));
        assertThat(r.pares()).isEqualTo(4);
    }

    @Test
    void conMuchosParesAjustaUnaRecta() {
        // real = 0,8 · fórmula + 60, con poco ruido.
        List<Par> pares = new ArrayList<>();
        for (int i = 0; i < 20; i++) {
            double f = 200 + i * 25;
            pares.add(new Par(f, 0.8 * f + 60 + (i % 2 == 0 ? 3 : -3)));
        }
        var r = CalibracionPeso.aplicar(500, pares);
        assertThat(r.pesoKg()).isCloseTo(460, within(2.0));
        // Poco error → rango estrecho (mínimo 5 %).
        assertThat(r.maxKg() / r.pesoKg()).isCloseTo(1.05, within(0.01));
    }

    @Test
    void ignoraParesInvalidos() {
        var r = CalibracionPeso.aplicar(500, List.of(new Par(0, 400), new Par(400, -1)));
        assertThat(r.pares()).isZero();
        assertThat(r.pesoKg()).isEqualTo(500);
    }
}
