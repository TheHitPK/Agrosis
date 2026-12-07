package com.tuempresa.agro.sanidad;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;

public final class GuiasDtos {

    private GuiasDtos() {
    }

    public enum TipoCertificado { BRUCELOSIS, TUBERCULOSIS, OTRO }

    /** Calculado al leer. USADA = todo lo que ampara ya se vendió con ella. */
    public enum Estado { VIGENTE, VENCIDA, USADA, ANULADA }

    public record Certificado(@NotNull TipoCertificado tipo, @Size(max = 40) String numero, LocalDate fecha) {
    }

    public record LoteItem(@NotNull UUID loteId, @NotNull @Positive @Max(1_000_000) Integer cantidad) {
    }

    public record GuiaRequest(
            /** Lo genera la app: reenviar la misma guía no la duplica. */
            @NotNull UUID id,
            @NotBlank @Size(max = 40) String numero,
            @NotNull GuiaMovilizacion.Motivo motivo,
            @NotNull LocalDate emitida,
            @NotNull LocalDate vence,
            @NotBlank @Size(max = 200) String destino,
            @Pattern(regexp = "^[VEJPGvejpg]-?\\d{8}-?\\d$", message = "RIF inválido (ej. J-12345678-9)") String destinoRif,
            @Size(max = 200) String destinoUbicacion,
            @Size(max = 120) String transportista,
            @Size(max = 15) String placa,
            @Size(max = 10) List<@Valid Certificado> certificados,
            @Size(max = 5000) List<UUID> animalIds,
            @Size(max = 50) List<@Valid LoteItem> lotes,
            @Size(max = 2000) String observacion) {
    }

    public record AnularRequest(@NotBlank @Size(max = 500) String motivo) {
    }

    /** Para el listado: sin el detalle de lo amparado. */
    public record GuiaResumen(UUID id, UUID establecimientoId, String numero, GuiaMovilizacion.Motivo motivo,
                              LocalDate emitida, LocalDate vence, String destino, Estado estado,
                              /** Animales amparados (individuales + los de los lotes). */
                              int cabezas, int vendidos, UUID documentoId) {
    }

    public record AnimalGuia(AnimalRef animal, boolean vendido) {
    }

    public record LoteGuia(UUID loteId, String codigo, int cantidad, int vendidos) {
    }

    public record GuiaDetalle(UUID id, UUID establecimientoId, String numero, GuiaMovilizacion.Motivo motivo,
                              LocalDate emitida, LocalDate vence, String destino, Estado estado, int cabezas,
                              int vendidos, UUID documentoId, String documentoTipo, String destinoRif,
                              String destinoUbicacion, String transportista, String placa,
                              List<Certificado> certificados, String observacion, String motivoAnulacion,
                              Instant creadoEn, List<AnimalGuia> animales, List<LoteGuia> lotes) {
    }
}
