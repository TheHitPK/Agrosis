package com.tuempresa.agro.produccion;

import java.util.Arrays;
import java.util.List;

/**
 * Ajusta el peso que da la fórmula de la foto con los pesajes de báscula del
 * mismo cliente: cada par es (peso por fórmula, peso real) de un animal
 * fotografiado y pesado con pocos días de diferencia.
 *
 * <ul>
 *   <li>Sin pares: la fórmula tal cual, con ±20 %.</li>
 *   <li>Menos de {@value #MIN_REGRESION} pares: se multiplica por la mediana de real/fórmula.</li>
 *   <li>Desde {@value #MIN_REGRESION}: recta real = a·fórmula + b (mínimos cuadrados),
 *       y el rango sale del error que tuvo la recta con esos mismos pares.</li>
 * </ul>
 */
final class CalibracionPeso {

    static final int MIN_REGRESION = 8;
    private static final double MARGEN_SIN_CALIBRAR = 0.20;
    private static final double Z90 = 1.645; // rango del 90 %

    record Par(double formula, double real) {
    }

    record Resultado(double pesoKg, double minKg, double maxKg, int pares) {
    }

    private CalibracionPeso() {
    }

    static Resultado aplicar(double formula, List<Par> pares) {
        List<Par> validos = pares.stream().filter(p -> p.formula() > 0 && p.real() > 0).toList();
        int n = validos.size();
        if (n == 0) {
            return rango(formula, MARGEN_SIN_CALIBRAR, 0);
        }
        double[] razones = validos.stream().mapToDouble(p -> p.real() / p.formula()).sorted().toArray();
        double factor = Math.clamp(mediana(razones), 0.3, 3.0);
        if (n < MIN_REGRESION) {
            double margen = n < 3 ? 0.15 : Math.clamp(Z90 * desvio(razones) / promedio(razones), 0.10, 0.25);
            return rango(formula * factor, margen, n);
        }

        double mx = validos.stream().mapToDouble(Par::formula).average().orElseThrow();
        double my = validos.stream().mapToDouble(Par::real).average().orElseThrow();
        double sxy = 0;
        double sxx = 0;
        for (Par p : validos) {
            sxy += (p.formula() - mx) * (p.real() - my);
            sxx += (p.formula() - mx) * (p.formula() - mx);
        }
        double a = sxx == 0 ? 0 : sxy / sxx;
        if (a < 0.2) {
            // Pares sin relación clara (todos del mismo tamaño, o ruidosos): mejor la razón.
            return rango(formula * factor, 0.15, n);
        }
        double b = my - a * mx;
        double suma = 0;
        for (Par p : validos) {
            double pred = a * p.formula() + b;
            double rel = (p.real() - pred) / pred;
            suma += rel * rel;
        }
        double sRel = Math.sqrt(suma / (n - 2));
        double peso = a * formula + b;
        if (peso <= 0) {
            return rango(formula * factor, 0.15, n);
        }
        return rango(peso, Math.clamp(Z90 * sRel, 0.05, 0.25), n);
    }

    private static Resultado rango(double peso, double margen, int pares) {
        return new Resultado(peso, peso * (1 - margen), peso * (1 + margen), pares);
    }

    private static double mediana(double[] ordenados) {
        int n = ordenados.length;
        return n % 2 == 1 ? ordenados[n / 2] : (ordenados[n / 2 - 1] + ordenados[n / 2]) / 2;
    }

    private static double promedio(double[] v) {
        return Arrays.stream(v).average().orElse(0);
    }

    private static double desvio(double[] v) {
        double m = promedio(v);
        return Math.sqrt(Arrays.stream(v).map(x -> (x - m) * (x - m)).sum() / Math.max(1, v.length - 1));
    }
}
