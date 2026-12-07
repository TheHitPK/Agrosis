package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

public final class ActivosDtos {

    private ActivosDtos() {
    }

    // ------------------------------------------------------------------ activos

    /** Alta o edición. En la edición, {@code activo = false} lo da de baja. */
    public record ActivoRequest(
            UUID id,
            @NotBlank @Size(max = 80) String nombre,
            @NotNull Activo.Tipo tipo,
            @Size(max = 60) String marca,
            @Size(max = 60) String modelo,
            @Size(max = 60) String serial,
            @Min(1900) @Max(2100) Integer anio,
            LocalDate fechaAdquisicion,
            @PositiveOrZero @DecimalMax("100000000") BigDecimal valorUsd,
            Activo.Medidor medidor,
            @PositiveOrZero @DecimalMax("9999999") BigDecimal lecturaInicial,
            @Positive @DecimalMax("9999999") BigDecimal servicioCada,
            @Min(1) @Max(3650) Integer servicioCadaDias,
            Boolean activo,
            @Size(max = 2000) String observacion,
            /** Depreciación lineal (opcional): años de vida útil y valor al final. */
            @Min(1) @Max(100) Integer vidaUtilAnios,
            @PositiveOrZero @DecimalMax("100000000") BigDecimal valorResidualUsd) {
    }

    /** Traslado a otra finca propia (queda en la bitácora). */
    public record TrasladoActivoRequest(@NotNull UUID establecimientoId, Instant fecha) {
    }

    /** Registro de bitácora; el id lo genera la app (reintento sin señal = no duplica). */
    public record RegistroRequest(
            @NotNull UUID id,
            @NotNull RegistroActivo.Tipo tipo,
            Instant fecha,
            @PositiveOrZero @DecimalMax("9999999") BigDecimal lectura,
            @Positive @DecimalMax("100000") BigDecimal litros,
            @Size(max = 2000) String descripcion) {
    }

    public record AnulacionRequest(@Size(max = 500) String motivo) {
    }

    public enum EstadoActivo { OPERATIVO, EN_REPARACION, BAJA }

    /** AL_DIA, PRONTO (≤ 10 % del intervalo o ≤ 7 días), VENCIDO o SIN_PLAN. */
    public enum EstadoServicio { AL_DIA, PRONTO, VENCIDO, SIN_PLAN }

    public record ActivoDto(
            UUID id, String nombre, Activo.Tipo tipo, String marca, String modelo, String serial, Short anio,
            LocalDate fechaAdquisicion, BigDecimal valorUsd, Activo.Medidor medidor, BigDecimal lecturaInicial,
            BigDecimal servicioCada, Short servicioCadaDias, boolean activo, String observacion,
            // calculado
            EstadoActivo estado, Instant fallaDesde, String falla,
            BigDecimal lecturaActual,
            Instant ultimoServicio,
            BigDecimal proximoServicioLectura, LocalDate proximoServicioFecha, EstadoServicio servicio,
            /** Horas o km de los últimos 30 días. */
            BigDecimal uso30,
            BigDecimal litros30,
            /** Litros por hora (o por km) en los últimos 30 días; null si no hay con qué calcularlo. */
            BigDecimal consumo,
            /** Si está dado en alquiler hoy: a quién y hasta cuándo (null = sin fecha). */
            String alquiladoA, LocalDate alquiladoHasta,
            Short vidaUtilAnios, BigDecimal valorResidualUsd,
            /** Depreciación lineal desde la adquisición (o el alta); null sin valor o sin vida útil. */
            BigDecimal depreciacionAnualUsd, BigDecimal depreciacionAcumuladaUsd, BigDecimal valorLibrosUsd,
            UUID establecimientoId) {
    }

    public record PanelActivos(List<ActivoDto> activos, int enReparacion, int servicioVencido, int servicioPronto) {
    }

    public record RegistroDto(UUID id, RegistroActivo.Tipo tipo, Instant fecha, BigDecimal lectura, BigDecimal litros,
                              String descripcion, boolean anulado, String motivoAnulacion) {
    }

    /** {@code gastos}: lo imputado al activo en finanzas; null si quien pide no gestiona. */
    public record ActivoDetalle(ActivoDto activo, List<RegistroDto> registros, List<AlquilerDto> alquileres,
                                com.tuempresa.agro.finanzas.FinanzasDtos.GastosImputados gastos) {
    }

    // ------------------------------------------------------------------ alquileres

    public record AlquilerRequest(
            UUID id,
            @NotNull Alquiler.Sentido sentido,
            @NotNull Alquiler.Objeto objeto,
            UUID activoId,
            UUID potreroId,
            @NotNull UUID contactoId,
            @NotBlank @Size(max = 200) String descripcion,
            @NotNull Alquiler.Modalidad modalidad,
            @NotNull @PositiveOrZero @DecimalMax("10000000") BigDecimal tarifaUsd,
            @Positive @DecimalMax("10000000") BigDecimal cantidad,
            @NotNull LocalDate inicio,
            LocalDate fin,
            @Size(max = 2000) String observacion) {
    }

    /** Terminar (o corregir el fin de) un alquiler. */
    public record FinRequest(@NotNull LocalDate fin) {
    }

    /**
     * CARGO por HORA o HECTAREA: con {@code cantidad} el monto se calcula con la
     * tarifa; un cargo extra o un PAGO llevan {@code montoUsd}.
     */
    public record MovimientoRequest(
            @NotNull UUID id,
            @NotNull MovimientoAlquiler.Tipo tipo,
            LocalDate fecha,
            @Positive @DecimalMax("1000000") BigDecimal cantidad,
            @Positive @DecimalMin("0.01") @DecimalMax("100000000") BigDecimal montoUsd,
            @Size(max = 60) String referencia,
            @Size(max = 2000) String observacion) {
    }

    /** En este orden se listan. */
    public enum EstadoAlquiler { VIGENTE, PROGRAMADO, TERMINADO, ANULADO }

    public record AlquilerDto(
            UUID id, Alquiler.Sentido sentido, Alquiler.Objeto objeto, UUID activoId, UUID potreroId, String bien,
            UUID contactoId, String contraparte, String descripcion, Alquiler.Modalidad modalidad,
            BigDecimal tarifaUsd, BigDecimal cantidad, LocalDate inicio, LocalDate fin, String observacion,
            EstadoAlquiler estado, String motivoAnulacion,
            /** Días o meses iniciados que van (solo DIA y MES). */
            Integer periodos,
            BigDecimal devengadoUsd, BigDecimal pagadoUsd, BigDecimal saldoUsd) {
    }

    /** Saldos: lo que falta cobrar (DADO) y lo que falta pagar (TOMADO), de los no anulados. */
    public record PanelAlquileres(List<AlquilerDto> alquileres, BigDecimal porCobrarUsd, BigDecimal porPagarUsd) {
    }

    public record MovimientoDto(UUID id, MovimientoAlquiler.Tipo tipo, LocalDate fecha, BigDecimal cantidad,
                                BigDecimal montoUsd, String referencia, String observacion, boolean anulado,
                                String motivoAnulacion) {
    }

    public record AlquilerDetalle(AlquilerDto alquiler, List<MovimientoDto> movimientos) {
    }
}
