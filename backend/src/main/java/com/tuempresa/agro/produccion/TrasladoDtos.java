package com.tuempresa.agro.produccion;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;

/** Traslado de animales a otra finca del mismo cliente. */
public final class TrasladoDtos {

    private TrasladoDtos() {
    }

    public record TrasladoRequest(
            /** Lo genera la app: reenviar el mismo traslado no lo duplica. */
            @NotNull UUID id,
            Instant fecha,
            @NotNull UUID destinoId,
            @NotEmpty @Size(max = 500) List<@NotNull UUID> animalIds,
            /** Rodeo de la finca de destino; sin rodeo si no viene. */
            UUID rodeoId,
            /** Guía SIGMAV de motivo TRASLADO de la finca de origen. */
            UUID guiaId,
            @Size(max = 2000) String observacion) {
    }

    public record TrasladoResultado(
            UUID trasladoId,
            UUID destinoId,
            /** Traslados registrados ahora. */
            int registrados,
            /** Ya estaban (reintento del mismo traslado). */
            int yaRegistrados,
            String guiaMovilizacion,
            List<AnimalRef> animales) {
    }
}
