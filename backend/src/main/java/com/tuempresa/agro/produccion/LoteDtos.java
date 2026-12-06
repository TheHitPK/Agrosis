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
            @Size(max = 2000) String observacion) {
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
            LocalDate retiroCarneHasta) {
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
            BigDecimal kgVendidos) {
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
            /** Lo imputado al lote en finanzas; null si quien pide no gestiona. */
            com.tuempresa.agro.finanzas.FinanzasDtos.GastosImputados gastos) {
    }
}
