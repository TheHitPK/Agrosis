package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

public final class LoteDtos {

    private LoteDtos() {
    }

    public record LoteRequest(
            /** Opcional: lo genera la app para que el alta sin señal no se duplique. */
            UUID id,
            @NotBlank @Size(max = 40) String codigo,
            @NotNull Short especieId,
            Integer razaId,
            @NotNull Lote.Proposito proposito,
            @Size(max = 80) String ubicacion,
            /** Por defecto, ahora. */
            Instant fechaIngreso,
            @PositiveOrZero @Max(3650) Integer edadIngresoDias,
            @NotNull @Positive @Max(1_000_000) Integer cantidad,
            /** Peso promedio por animal al ingresar. */
            @Positive @DecimalMax("400") BigDecimal pesoPromedioKg,
            @Size(max = 2000) String observacion,
            /** Gallos (o patos machos) entre los que entran: solo reproductoras y patio. */
            @PositiveOrZero @Max(1_000_000) Integer machos) {
    }

    public record EventoLoteRequest(
            UUID id,
            @NotNull EventoLote.Tipo tipo,
            Instant fecha,
            @Positive @Max(10_000_000) Integer cantidad,
            @Positive @DecimalMax("1000000") BigDecimal kg,
            Map<String, Object> datos,
            @Size(max = 2000) String observacion) {
    }

    /**
     * Partir un lote: {@code cantidad} animales pasan a un lote nuevo con id
     * {@code id} (lo genera la app: reenviar no duplica) y código {@code codigo},
     * en la misma finca o en {@code destinoId} (otra propia; la guía, de TRASLADO).
     */
    public record DivisionLoteRequest(
            @NotNull UUID id,
            @NotBlank @Size(max = 40) String codigo,
            @NotNull @Positive @Max(1_000_000) Integer cantidad,
            /** Por defecto, ahora. */
            Instant fecha,
            /** Null = la misma finca. */
            UUID destinoId,
            @Size(max = 80) String ubicacion,
            UUID guiaId,
            @Size(max = 2000) String observacion,
            /** Gallos entre los separados (reproductoras y patio). */
            @PositiveOrZero Integer machos) {
    }

    public record LoteResumen(
            UUID id,
            UUID establecimientoId,
            String codigo,
            Short especieId,
            String especie,
            ProduccionDtos.RazaDto raza,
            Lote.Proposito proposito,
            String ubicacion,
            Lote.Estado estado,
            Instant fechaIngreso,
            Instant fechaCierre,
            /** Edad de los animales hoy (o al cierre). */
            int edadDias,
            int cantidadInicial,
            int cantidadActual,
            int muertes,
            BigDecimal mortalidadPct,
            BigDecimal pesoPromedioKg,
            Instant fechaUltimoPeso,
            /** Null si hoy no está en retiro. */
            LocalDate retiroCarneHasta,
            /** Huevos que no se venden hasta ese día; null si hoy no está en retiro. */
            LocalDate retiroHuevoHasta) {
    }

    /**
     * Indicadores calculados al leer. Null cuando faltan datos para calcularlos.
     *
     * @param conversion          kg de alimento por kg de carne producida (engorde/levante)
     * @param gananciaDiariaG     g/día por animal entre las dos últimas pesadas
     * @param posturaPct          huevos ÷ (aves × días) en los últimos 7 días
     * @param consumoGDia         g de alimento por animal y día en los últimos 7 días
     */
    public record Indicadores(
            BigDecimal mortalidadPct,
            BigDecimal conversion,
            BigDecimal gananciaDiariaG,
            BigDecimal posturaPct,
            long huevosTotal,
            Long huevos7Dias,
            BigDecimal alimentoKg,
            BigDecimal consumoGDia,
            int descartes,
            int vendidos,
            BigDecimal kgVendidos,
            long huevosVendidos,
            /** Aptos para la venta: recogidos fuera del retiro − rotos − vendidos. */
            long huevosEnExistencia,
            /** Recogidos durante un retiro de huevo: se descartan. */
            long huevosEnRetiro,
            /** Animales que pasaron a otro lote al partirlo. */
            int separados,
            /** Gallos y hembras (null si el lote no es de reproductoras ni de patio). */
            Integer machos,
            Integer hembras,
            /** Huevos apartados para incubar que todavía no se pusieron. */
            long huevosIncubables,
            /** Nacidos ÷ huevos puestos de las incubaciones que ya nacieron; null si no hay. */
            BigDecimal nacimientoPct) {
    }

    /**
     * Una puesta a incubar.
     *
     * @param eclosionProbable fecha + 21 días (gallina) o 28 (pato)
     * @param nacimientoPct    nacidos ÷ huevos puestos
     * @param fertilidadPct    (puestos − infértiles) ÷ puestos, si se contaron los infértiles
     */
    public record IncubacionDto(
            UUID id,
            Instant fecha,
            String metodo,
            int huevos,
            boolean comprados,
            LocalDate eclosionProbable,
            UUID eclosionId,
            Instant fechaEclosion,
            Integer nacidos,
            Integer infertiles,
            BigDecimal nacimientoPct,
            BigDecimal fertilidadPct,
            String loteId,
            String loteCodigo,
            boolean vendidos) {
    }

    public record EventoLoteDto(
            UUID id,
            Instant fecha,
            EventoLote.Tipo tipo,
            Integer cantidad,
            BigDecimal kg,
            Map<String, Object> datos,
            String observacion,
            boolean anulado,
            Instant registradoEn) {
    }

    public record LoteDetalle(
            LoteResumen lote,
            int edadIngresoDias,
            Indicadores indicadores,
            List<EventoLoteDto> eventos,
            /** Puestas a incubar, la más reciente primero (vacía si no es de aves). */
            List<IncubacionDto> incubaciones,
            /** Lo imputado al lote en finanzas; null si quien pide no gestiona. */
            com.tuempresa.agro.finanzas.FinanzasDtos.GastosImputados gastos,
            /** Costo y resultado del lote; null si quien pide no gestiona. */
            EconomiaLote economia) {
    }

    public record RubroLote(com.tuempresa.agro.finanzas.CategoriaGasto categoria, String etiqueta, BigDecimal usd) {
    }

    /**
     * Costo y resultado del lote, calculado al leer. Costo = compra del lote
     * (líneas COMPRA_ANIMALES imputadas) + demás gastos imputados (menos
     * MEDICAMENTOS, que cuentan al aplicarse) + sanidad aplicada.
     */
    public record EconomiaLote(
            BigDecimal compraUsd,
            /** Gastos imputados sin la compra ni los medicamentos. */
            BigDecimal gastosUsd,
            List<RubroLote> gastosPorCategoria,
            /** Vacunas y tratamientos aplicados (costo del botiquín). */
            BigDecimal sanidadUsd,
            BigDecimal costoTotalUsd,
            /** Costo total ÷ animales que entraron. */
            BigDecimal costoPorAnimalUsd,
            /** Costo total ÷ kg producidos (vendidos + en pie); null sin pesos. */
            BigDecimal costoKgUsd,
            /** Suma de los precios de las ventas de animales vigentes. */
            BigDecimal ventasUsd,
            /** Suma de los precios de las ventas de huevos vigentes. */
            BigDecimal ventasHuevosUsd,
            /** Costo total ÷ huevos recogidos; null si no es de postura o no hay huevos. */
            BigDecimal costoPorHuevoUsd,
            /** Precio promedio del huevo vendido; null sin ventas de huevos con precio. */
            BigDecimal precioHuevoUsd,
            /** Precio del kilo de las ventas con precio y kg; null si no hay. */
            BigDecimal precioKgUsd,
            /** Animales que quedan × peso promedio × precio del kilo; 0 si el lote cerró; null si falta un dato. */
            BigDecimal valorEnPieUsd,
            /**
             * Ventas (animales + huevos) + valor en pie − costo; null si no se puede valorar lo que
             * queda. En postura, sin precio del kilo las aves que quedan cuentan 0 (con aviso).
             */
            BigDecimal resultadoUsd,
            List<String> avisos) {
    }
}
