package com.tuempresa.agro.recursos;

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
import jakarta.validation.constraints.Size;

public final class RecursosDtos {

    private RecursosDtos() {
    }

    // ------------------------------------------------------------------ pedidos

    /**
     * Alta o edición de un potrero. {@code vertices} = lista de [latitud, longitud]
     * (sin repetir el primero al final). Con vértices, la superficie se calcula.
     */
    public record PotreroRequest(
            UUID id,
            @NotBlank @Size(max = 80) String nombre,
            @Size(min = 3, max = 500) List<@NotNull @Size(min = 2, max = 2) List<@NotNull Double>> vertices,
            @Positive @DecimalMax("100000") BigDecimal superficieHa,
            @Size(max = 80) String pasto,
            @Min(1) @Max(365) Integer descansoObjetivoDias,
            /** Solo en la edición: false da de baja el potrero. */
            Boolean activo,
            @Size(max = 2000) String observacion) {
    }

    public record FuenteAguaRequest(
            UUID id,
            @NotBlank @Size(max = 80) String nombre,
            @NotNull FuenteAgua.Tipo tipo,
            UUID potreroId,
            @DecimalMin("-90") @DecimalMax("90") Double latitud,
            @DecimalMin("-180") @DecimalMax("180") Double longitud,
            @Positive @Max(1_000_000_000) Integer capacidadLitros,
            @Size(max = 2000) String observacion) {
    }

    /** {@code fecha}: desde cuándo (se secó hace una semana); por defecto, ahora. */
    public record EstadoFuenteRequest(@NotNull FuenteAgua.Estado estado, Instant fecha,
                                      @Size(max = 2000) String observacion) {
    }

    /**
     * Mover un rodeo. {@code potreroId} null = sacarlo sin destino. El id lo
     * genera la app: un reintento sin señal no duplica.
     */
    public record MovimientoRequest(
            @NotNull UUID id,
            /** El rodeo o el lote que se mueve: uno de los dos. */
            UUID rodeoId,
            UUID loteId,
            UUID potreroId,
            /** Por defecto, ahora. */
            Instant fecha,
            @Size(max = 2000) String observacion) {
    }

    public record AnulacionRequest(@Size(max = 500) String motivo) {
    }

    // ------------------------------------------------------------------ respuestas

    public enum EstadoPotrero { OCUPADO, DESCANSO, LISTO, SIN_USO, BAJA }

    /** Quién está en el potrero: un rodeo o un lote ({@code rodeo} es el nombre para mostrar de cualquiera). */
    public record Ocupante(UUID registroId, UUID rodeoId, UUID loteId, String rodeo, Instant desde, int cabezas,
                           BigDecimal ua) {
    }

    public record PotreroEstado(
            UUID id, String nombre, List<List<Double>> vertices, Double centroLat, Double centroLng,
            BigDecimal superficieHa, String pasto, int descansoObjetivoDias, boolean activo, String observacion,
            EstadoPotrero estado,
            /** Días desde que entró el primer rodeo que sigue ahí. */
            Integer diasOcupacion,
            /** Días desde la última salida (si está vacío). */
            Integer diasDescanso,
            /** Fecha en que cumple el descanso objetivo (si está en descanso). */
            LocalDate listoEl,
            /** Unidades animales (450 kg) por hectárea de los rodeos que están ahí. */
            BigDecimal cargaUaHa,
            List<Ocupante> ocupantes,
            /** Potreros activos cuyo dibujo pisa a este (aviso: alguno está mal dibujado). */
            List<String> superpuestoCon) {
    }

    public record RodeoUbicacion(UUID id, String nombre, int cabezas, BigDecimal ua, UUID potreroId,
                                 UUID registroId, Instant desde) {
    }

    /** Lote activo de la finca y el potrero donde está (null = en galpón o corral). */
    public record LoteUbicacion(UUID id, String codigo, String especie, int cabezas, BigDecimal ua, UUID potreroId,
                                UUID registroId, Instant desde) {
    }

    public record FuenteAguaDto(UUID id, String nombre, FuenteAgua.Tipo tipo, UUID potreroId, Double latitud,
                                Double longitud, Integer capacidadLitros, FuenteAgua.Estado estado,
                                Instant estadoDesde, String observacion) {
    }

    /** Todo lo que necesita la pantalla de potreros de una finca (una sola lectura, cacheable sin señal). */
    public record PanelPastoreo(
            Double centroLat, Double centroLng,
            BigDecimal superficieTotalHa, int ocupados, int listos, int enDescanso,
            List<PotreroEstado> potreros, List<RodeoUbicacion> rodeos, List<LoteUbicacion> lotes,
            List<FuenteAguaDto> fuentes) {
    }

    /** {@code rodeo} = nombre del rodeo o "Lote <código>". */
    public record RegistroDto(UUID id, UUID rodeoId, UUID loteId, String rodeo, Instant entrada, Instant salida, int dias,
                              int cabezas, String observacion, boolean anulado, String motivoAnulacion) {
    }

    /** Un tramo del historial de una fuente: {@code hasta} null = sigue así. */
    public record TramoEstadoAgua(FuenteAgua.Estado estado, Instant desde, Instant hasta, int dias,
                                  String observacion) {
    }

    /**
     * Historial de una fuente (lo más nuevo primero) y los días de los últimos
     * 365 que pasó en cada estado.
     */
    public record HistorialFuente(FuenteAguaDto fuente, List<TramoEstadoAgua> tramos,
                                  java.util.Map<FuenteAgua.Estado, Integer> diasUltimoAnio) {
    }

    public record PotreroDetalle(PotreroEstado potrero, List<RegistroDto> historial, List<FuenteAguaDto> fuentes,
                                 /** Promedios de las estadías y descansos ya cerrados. */
                                 Integer promedioOcupacionDias, Integer promedioDescansoDias) {
    }
}
