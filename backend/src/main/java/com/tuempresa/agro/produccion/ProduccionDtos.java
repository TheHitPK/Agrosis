package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

public final class ProduccionDtos {

    private ProduccionDtos() {
    }

    // ---------- Catálogos ----------
    public record EspecieDto(Short id, String codigo, String nombre, boolean manejoIndividual, boolean manejoLote) {
        static EspecieDto de(Especie e) {
            return new EspecieDto(e.getId(), e.getCodigo(), e.getNombre(), e.isManejoIndividual(), e.isManejoLote());
        }
    }

    public record RazaDto(Integer id, String nombre, boolean propia) {
        static RazaDto de(Raza r) {
            return r == null ? null : new RazaDto(r.getId(), r.getNombre(), r.getClienteId() != null);
        }
    }

    // ---------- Rodeos ----------
    public record RodeoRequest(
            @NotBlank @Size(max = 100) String nombre,
            @NotNull Rodeo.Proposito proposito,
            Short especieId) {
    }

    public record RodeoDto(UUID id, String nombre, Rodeo.Proposito proposito, Short especieId) {
        static RodeoDto de(Rodeo r) {
            return r == null ? null : new RodeoDto(r.getId(), r.getNombre(), r.getProposito(), r.getEspecieId());
        }
    }

    // ---------- Animales ----------
    public record AnimalRequest(
            @NotBlank @Size(max = 40) String identificacion,
            @Size(max = 80) String nombre,
            @NotNull Animal.Sexo sexo,
            Short especieId,
            Integer razaId,
            LocalDate fechaNacimiento,
            @NotNull Animal.Origen origen,
            UUID rodeoId,
            UUID madreId,
            /** Fecha del ingreso (compra / inventario inicial). Por defecto, ahora. */
            Instant fechaIngreso,
            @Positive @DecimalMax("2500") BigDecimal pesoKg,
            @Size(max = 2000) String observacion,
            /** Solo hembras compradas o de inventario inicial: partos antes de llegar a la finca. */
            @PositiveOrZero @Max(25) Integer partosPrevios,
            /** Compra: precio pagado; inventario inicial: valor asignado. No aplica a nacidos en la finca. */
            @PositiveOrZero @DecimalMax("1000000") BigDecimal costoInicialUsd,
            /** Opcional: lo genera la app para el alta sin señal; reenviarla devuelve el mismo animal. */
            UUID id) {
    }

    public record AnimalRef(UUID id, String identificacion, String nombre) {
        public static AnimalRef de(Animal a) {
            return a == null ? null : new AnimalRef(a.getId(), a.getIdentificacion(), a.getNombre());
        }
    }

    /** Una etiqueta de la hoja imprimible de QR. */
    public record EtiquetaQr(UUID animalId, String identificacion, String nombre, Animal.Sexo sexo, String rodeo,
                             String qrUrl) {
    }

    public record AnimalResumen(
            UUID id,
            UUID establecimientoId,
            String identificacion,
            String nombre,
            Animal.Sexo sexo,
            Short especieId,
            RazaDto raza,
            CategoriaBovina categoria,
            String categoriaEtiqueta,
            Integer edadMeses,
            RodeoDto rodeo,
            Animal.Estado estado,
            BigDecimal pesoActualKg,
            Instant fechaUltimoPeso,
            Animal.EstadoReproductivo estadoReproductivo,
            /** Null si no está en retiro hoy. */
            LocalDate retiroCarneHasta,
            BigDecimal condicionCorporal,
            /** Foto actual (con su arete); se descarga de /api/archivos/{fotoId}. */
            UUID fotoId) {
    }

    /**
     * Una página del hato, con los totales de la finca entera (no de la página):
     * {@code total} = los que cumplen el filtro; {@code activos}, {@code prenadas}
     * y {@code porCategoria} = los activos, sin filtrar por categoría ni texto.
     */
    public record PaginaAnimales(
            List<AnimalResumen> animales,
            int desde,
            int total,
            int activos,
            int prenadas,
            Map<String, Integer> porCategoria) {
    }

    /** Próxima dosis pendiente de un producto (la última aplicación manda). */
    public record ProximaDosis(String producto, EventoAnimal.Tipo tipo, LocalDate fecha, boolean vencida) {
    }

    public record Salud(
            LocalDate retiroCarneHasta,
            LocalDate retiroLecheHasta,
            BigDecimal condicionCorporal,
            Animal.Apetito apetito,
            Instant fechaUltimaRevision,
            List<ProximaDosis> proximasDosis) {
    }

    /** Hembra con una cría al pie sin destetar. */
    public record Amamantando(AnimalRef cria, int dias) {
    }

    /**
     * Ciclo reproductivo de una hembra (se calcula al leer). Lo de camada e
     * indicadores de granja es de cerdas; en el resto queda null.
     */
    public record Reproduccion(
            LocalDate ultimoServicio,
            /** Último servicio + gestación de la especie (solo servida o preñada). */
            LocalDate partoProbable,
            Integer diasGestacion,
            /** Celos servidos en este ciclo (más de uno = repitió). */
            int celosServidos,
            /** Nacidos vivos del parto sin destetar. */
            Integer camadaAlPie,
            LocalDate fechaPartoCamada,
            Integer diasLactancia,
            /** Días desde el destete sin volver a servirla. */
            Integer diasDesdeDestete,
            /** Días del último destete al primer servicio siguiente. */
            Integer intervaloDesteteServicio,
            int partosRegistrados,
            Integer intervaloPartosDias,
            BigDecimal partosPorAnio,
            BigDecimal promedioNacidosTotales,
            BigDecimal promedioNacidosVivos,
            BigDecimal promedioDestetados,
            BigDecimal mortalidadLactanciaPct,
            BigDecimal destetadosPorAnio) {
    }

    /** Desempeño de un macho como reproductor. */
    public record ComoPadre(int servicios, int crias, List<AnimalRef> ultimasCrias) {
    }

    public record EventoDto(
            UUID id,
            Instant fecha,
            EventoAnimal.Tipo tipo,
            BigDecimal pesoKg,
            Map<String, Object> datos,
            String observacion,
            boolean anulado,
            Instant registradoEn) {
    }

    public record AnimalDetalle(
            AnimalResumen animal,
            LocalDate fechaNacimiento,
            Animal.Origen origen,
            AnimalRef madre,
            AnimalRef padre,
            List<AnimalRef> crias,
            int numeroPartos,
            Instant fechaUltimoParto,
            boolean destetado,
            Instant fechaBaja,
            /** Ganancia diaria de peso entre las dos últimas pesadas (kg/día). */
            BigDecimal gdpKgDia,
            UUID qrToken,
            /** Contenido del QR del arete. */
            String qrUrl,
            Salud salud,
            /** Solo hembras con cría al pie. */
            Amamantando amamantando,
            /** Solo machos. */
            ComoPadre comoPadre,
            /** Solo hembras. */
            Reproduccion reproduccion,
            List<EventoDto> eventos) {
    }

    // ---------- Eventos ----------
    public record CriaRequest(
            @NotBlank @Size(max = 40) String identificacion,
            @NotNull Animal.Sexo sexo,
            Integer razaId,
            @Positive @DecimalMax("120") BigDecimal pesoKg) {
    }

    public record EventoRequest(
            /** Opcional: lo genera la app offline para que reintentar no duplique. */
            UUID id,
            @NotNull EventoAnimal.Tipo tipo,
            Instant fecha,
            @Positive @DecimalMax("2500") BigDecimal pesoKg,
            Map<String, Object> datos,
            @Size(max = 2000) String observacion,
            /** Solo PARTO: registra también a la cría como animal nuevo. */
            @Valid CriaRequest cria) {
    }
}
