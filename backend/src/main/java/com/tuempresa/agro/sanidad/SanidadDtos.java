package com.tuempresa.agro.sanidad;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.produccion.EventoAnimal;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;

public final class SanidadDtos {

    private SanidadDtos() {
    }

    public enum Via { SUBCUTANEA, INTRAMUSCULAR, INTRAVENOSA, ORAL, POUR_ON, INTRAMAMARIA, OTRA }

    // ---------- Productos ----------
    public record ProductoRequest(
            @NotBlank @Size(max = 120) String nombre,
            @NotNull ProductoSanitario.Tipo tipo,
            @Size(max = 120) String principioActivo,
            ProductoSanitario.Unidad unidad,
            @PositiveOrZero @Max(365) Integer retiroCarneDias,
            @PositiveOrZero @Max(365) Integer retiroLecheDias,
            @PositiveOrZero @Max(365) Integer retiroHuevoDias,
            @PositiveOrZero @DecimalMax("100000") BigDecimal costoUnidadUsd) {
    }

    public record ProductoDto(UUID id, String nombre, ProductoSanitario.Tipo tipo, String principioActivo,
                              ProductoSanitario.Unidad unidad, int retiroCarneDias, int retiroLecheDias,
                              int retiroHuevoDias, BigDecimal costoUnidadUsd) {
        static ProductoDto de(ProductoSanitario p) {
            return new ProductoDto(p.getId(), p.getNombre(), p.getTipo(), p.getPrincipioActivo(), p.getUnidad(),
                    p.getRetiroCarneDias(), p.getRetiroLecheDias(), p.getRetiroHuevoDias(), p.getCostoUnidadUsd());
        }
    }

    // ---------- Aplicaciones ----------
    public record AplicacionRequest(
            /** Lo genera la app: reenviar la misma aplicación no la duplica. */
            UUID loteId,
            @NotNull EventoAnimal.Tipo tipo,
            /** Del catálogo (recomendado: trae retiro y costo). */
            UUID productoId,
            /** Solo si no se usa el catálogo; sin retiro ni costo. */
            @Size(max = 120) String productoNombre,
            @Positive @DecimalMax("10000") BigDecimal dosis,
            Via via,
            Instant fecha,
            /** A quiénes: lista explícita, o todo un rodeo, o todo el establecimiento. */
            @Size(max = 5000) List<UUID> animalIds,
            UUID rodeoId,
            Boolean todoElEstablecimiento,
            LocalDate proximaDosis,
            @Size(max = 500) String diagnostico,
            @Size(max = 120) String aplicadoPor,
            @Size(max = 2000) String observacion) {
    }

    public record AplicacionResultado(
            int aplicados,
            /** Ya estaban registrados (reintento con el mismo loteId). */
            int repetidos,
            /** En rodeo/finca: animales que aún no habían nacido en la fecha de aplicación. */
            int omitidos,
            List<AnimalRef> animales,
            LocalDate retiroCarneHasta,
            LocalDate retiroLecheHasta,
            BigDecimal costoTotalUsd) {
    }

    // ---------- Agenda ----------
    public record DosisPendiente(AnimalRef animal, String producto, EventoAnimal.Tipo tipo, LocalDate fecha,
                                 boolean vencida) {
    }

    public record EnRetiro(AnimalRef animal, LocalDate carneHasta, LocalDate lecheHasta) {
    }

    public record Agenda(LocalDate hasta, List<DosisPendiente> dosis, List<EnRetiro> enRetiro) {
    }
}
