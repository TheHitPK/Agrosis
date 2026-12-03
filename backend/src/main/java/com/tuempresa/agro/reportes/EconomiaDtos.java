package com.tuempresa.agro.reportes;

import java.math.BigDecimal;
import java.util.List;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.finanzas.CategoriaGasto;
import com.tuempresa.agro.produccion.Animal;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;

public final class EconomiaDtos {

    private EconomiaDtos() {
    }

    /** De dónde sale el valor del animal. */
    public enum OrigenValor {
        /** Peso actual × precio de referencia del kilo. */
        ESTIMADO,
        /** Precio real de la venta. */
        VENTA,
        /** Murió: no vale nada. */
        MUERTE,
        /** Falta el peso o el precio de referencia. */
        SIN_DATOS
    }

    public record Rubro(CategoriaGasto categoria, String etiqueta, BigDecimal usd) {
    }

    public record EconomiaAnimal(
            AnimalRef animal,
            String categoria,
            Animal.Estado estado,
            int diasEnFinca,
            /** Precio de compra o valor de inventario; null si nació en la finca o no se cargó. */
            BigDecimal costoInicialUsd,
            /** Vacunas, desparasitantes y tratamientos aplicados (según el costo del botiquín). */
            BigDecimal sanidadUsd,
            /** Su parte de los gastos de la finca (alimento, mano de obra…), por días en la finca. */
            BigDecimal gastosFincaUsd,
            /** Desglose de gastosFincaUsd; solo en la consulta de un animal. */
            List<Rubro> gastosPorCategoria,
            BigDecimal costoTotalUsd,
            BigDecimal costoDiaUsd,
            BigDecimal pesoKg,
            BigDecimal precioKgUsd,
            OrigenValor origenValor,
            BigDecimal valorUsd,
            /** valor − costo total; null si no hay valor. */
            BigDecimal gananciaUsd,
            /** Qué falta cargar para que el cálculo sea completo. */
            List<String> avisos) {
    }

    public record Totales(int animales, BigDecimal costoUsd, BigDecimal valorUsd, BigDecimal gananciaUsd,
                          /** Animales con datos faltantes (sin costo inicial, peso o precio): el total no es exacto. */
                          int incompletos) {
    }

    public record EconomiaHato(
            /** Activos: valor estimado. */
            Totales activos,
            /** Vendidos y muertos: resultado ya realizado. */
            Totales cerrados,
            /** Gastos de meses sin animales en la finca: no se pudieron repartir. */
            BigDecimal gastosSinRepartirUsd,
            List<PrecioKg> precios,
            List<EconomiaAnimal> animales) {
    }

    public record PrecioKg(String categoria, String etiqueta, BigDecimal usdKg) {
    }

    public record PrecioKgRequest(
            @NotNull @Pattern(regexp = "GENERAL|BECERRO|BECERRA|MAUTE|MAUTA|NOVILLO|NOVILLA|TORO|VACA") String categoria,
            /** Null = quitar el precio de esa categoría (usa el GENERAL). */
            @DecimalMin(value = "0.001") @DecimalMax(value = "99.999") BigDecimal usdKg) {
    }

    public record PreciosRequest(@NotNull @Size(max = 20) List<@Valid PrecioKgRequest> precios) {
    }

    public record CostoInicialRequest(@PositiveOrZero @DecimalMax("1000000") BigDecimal costoUsd) {
    }
}
