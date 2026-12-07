package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;

/** Venta de varios animales de una vez (un despacho al matadero o a un comprador). */
public final class VentaVariosDtos {

    private VentaVariosDtos() {
    }

    public record AnimalVendido(
            @NotNull UUID animalId,
            @Positive @DecimalMax("2500") BigDecimal pesoKg,
            /** Precio de este animal; solo si la venta no trae precio total ni por kilo. */
            @PositiveOrZero BigDecimal precioUsd) {
    }

    public record VentaVariosRequest(
            /** Lo genera la app: reenviar la misma venta no la duplica. */
            @NotNull UUID id,
            Instant fecha,
            @NotEmpty @Size(max = 500) List<@Valid AnimalVendido> animales,
            /** Se reparte por peso (si todos lo traen) o en partes iguales. */
            @PositiveOrZero BigDecimal precioTotalUsd,
            /** Precio de cada animal = su peso × este precio. */
            @PositiveOrZero @DecimalMax("100") BigDecimal precioKgUsd,
            @Size(max = 200) String comprador,
            UUID guiaId,
            @Size(max = 60) String guiaMovilizacion,
            @Size(max = 2000) String observacion) {
    }

    public record LineaVendida(AnimalRef animal, BigDecimal pesoKg, BigDecimal precioUsd) {
    }

    public record VentaVariosResultado(
            UUID ventaId,
            /** Ventas registradas ahora. */
            int registradas,
            /** Ya estaban (reintento de la misma venta). */
            int yaRegistradas,
            BigDecimal totalUsd,
            BigDecimal kgTotal,
            /** Número de la guía SIGMAV, si la venta llevó guía. */
            String guiaMovilizacion,
            List<LineaVendida> animales) {
    }
}
