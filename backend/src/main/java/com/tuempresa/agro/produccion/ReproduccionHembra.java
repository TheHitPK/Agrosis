package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Set;

import com.tuempresa.agro.produccion.EventoAnimal.Tipo;
import com.tuempresa.agro.produccion.ProduccionDtos.Reproduccion;

/**
 * Ciclo reproductivo de una hembra, calculado al leer desde su historial:
 * parto probable, camada al pie y, en cerdas, los indicadores de la granja
 * (nacidos vivos, destetados por parto y por año, intervalo entre partos,
 * mortalidad en lactancia, días del destete al servicio).
 */
public final class ReproduccionHembra {

    /** Servicios a menos de estos días del anterior son del mismo celo (en cerdas se sirve 2–3 veces). */
    static final int DIAS_MISMO_CELO = 5;

    public static final String DATO_VIVOS = "nacidosVivos";
    public static final String DATO_MUERTOS = "nacidosMuertos";
    public static final String DATO_MOMIFICADOS = "momificados";
    public static final String DATO_DESTETADOS = "destetados";

    private ReproduccionHembra() {
    }

    /** Parto vigente y su camada, si todavía no se destetó (null = no hay camada al pie). */
    public record CamadaAlPie(LocalDate parto, Integer vivos) {
    }

    private static List<EventoAnimal> vigentes(List<EventoAnimal> historial) {
        Set<String> anulados = new java.util.HashSet<>();
        historial.stream().filter(e -> e.getTipo() == Tipo.ANULACION)
                .map(e -> e.dato(ProyeccionAnimal.DATO_EVENTO_ANULADO)).forEach(anulados::add);
        return historial.stream()
                .filter(e -> e.getTipo() != Tipo.ANULACION && !anulados.contains(e.getId().toString()))
                .sorted(Comparator.comparing(EventoAnimal::getFecha).thenComparing(EventoAnimal::getRegistradoEn))
                .toList();
    }

    private static LocalDate dia(EventoAnimal e) {
        return e.getFecha().atZone(AnimalService.ZONA).toLocalDate();
    }

    private static Integer entero(EventoAnimal e, String clave) {
        String v = e.dato(clave);
        return v == null ? null : (int) Double.parseDouble(v);
    }

    /** El último parto, si después no hubo destete de su camada. */
    public static CamadaAlPie camadaAlPie(List<EventoAnimal> historial) {
        CamadaAlPie camada = null;
        for (EventoAnimal e : vigentes(historial)) {
            if (e.getTipo() == Tipo.PARTO) {
                camada = new CamadaAlPie(dia(e), entero(e, DATO_VIVOS));
            } else if (e.getTipo() == Tipo.DESTETE_CAMADA) {
                camada = null;
            }
        }
        return camada;
    }

    public static Reproduccion calcular(short especieId, Animal.EstadoReproductivo estado, List<EventoAnimal> historial,
                                        LocalDate hoy) {
        List<EventoAnimal> ev = vigentes(historial);
        boolean cerda = especieId == Especie.PORCINO;

        LocalDate inicioCiclo = null;      // último parto o destete: lo que abre un ciclo nuevo
        LocalDate ultimoDestete = null;
        LocalDate primerServicioCiclo = null, ultimoServicio = null;
        int celos = 0;
        Integer intervaloDesteteServicio = null;
        CamadaAlPie alPie = null;

        List<LocalDate> partos = new ArrayList<>();
        int partosConDatos = 0, vivos = 0, totales = 0;
        int destetes = 0, destetados = 0, vivosDestetados = 0;

        for (EventoAnimal e : ev) {
            LocalDate d = dia(e);
            switch (e.getTipo()) {
                case SERVICIO -> {
                    if (ultimoServicio == null || ChronoUnit.DAYS.between(ultimoServicio, d) > DIAS_MISMO_CELO) {
                        celos++;
                        if (primerServicioCiclo == null && ultimoDestete != null && ultimoDestete.equals(inicioCiclo)) {
                            intervaloDesteteServicio = (int) ChronoUnit.DAYS.between(ultimoDestete, d);
                        }
                        if (primerServicioCiclo == null) {
                            primerServicioCiclo = d;
                        }
                    }
                    ultimoServicio = d;
                }
                case PARTO -> {
                    partos.add(d);
                    Integer v = entero(e, DATO_VIVOS);
                    if (v != null) {
                        partosConDatos++;
                        vivos += v;
                        totales += v + nz(entero(e, DATO_MUERTOS)) + nz(entero(e, DATO_MOMIFICADOS));
                    }
                    alPie = new CamadaAlPie(d, v);
                    inicioCiclo = d;
                    primerServicioCiclo = null;
                    ultimoServicio = null;
                    celos = 0;
                }
                case DESTETE_CAMADA -> {
                    Integer n = entero(e, DATO_DESTETADOS);
                    if (n != null) {
                        destetes++;
                        destetados += n;
                        if (alPie != null && alPie.vivos() != null) {
                            vivosDestetados += alPie.vivos();
                        }
                    }
                    alPie = null;
                    ultimoDestete = d;
                    inicioCiclo = d;
                }
                default -> {
                    // El resto no cambia el ciclo.
                }
            }
        }

        if (!cerda) {
            alPie = null; // las crías de las otras especies se llevan una por una (ver "amamantando")
        }
        boolean gestando =estado == Animal.EstadoReproductivo.SERVIDA || estado == Animal.EstadoReproductivo.PRENADA;
        Integer gest = Especie.diasGestacion(especieId);
        LocalDate partoProbable = gestando && ultimoServicio != null && gest != null ? ultimoServicio.plusDays(gest) : null;
        Integer diasGestacion = gestando && ultimoServicio != null
                ? (int) ChronoUnit.DAYS.between(ultimoServicio, hoy) : null;
        Integer diasLactancia = alPie == null ? null : (int) ChronoUnit.DAYS.between(alPie.parto(), hoy);
        Integer diasDesdeDestete = ultimoDestete != null && ultimoDestete.equals(inicioCiclo) && ultimoServicio == null
                ? (int) ChronoUnit.DAYS.between(ultimoDestete, hoy) : null;

        Integer intervaloPartos = null;
        if (partos.size() >= 2) {
            intervaloPartos = (int) (ChronoUnit.DAYS.between(partos.getFirst(), partos.getLast()) / (partos.size() - 1));
        }
        BigDecimal promVivos = cerda && partosConDatos > 0 ? div(vivos, partosConDatos, 1) : null;
        BigDecimal promTotales = cerda && partosConDatos > 0 ? div(totales, partosConDatos, 1) : null;
        BigDecimal promDestetados = cerda && destetes > 0 ? div(destetados, destetes, 1) : null;
        BigDecimal mortalidad = cerda && vivosDestetados > 0
                ? div(Math.max(0, vivosDestetados - destetados) * 100, vivosDestetados, 1) : null;
        BigDecimal partosAnio = intervaloPartos != null && intervaloPartos > 0 ? div(365, intervaloPartos, 2) : null;
        BigDecimal destetadosAnio = promDestetados != null && partosAnio != null
                ? promDestetados.multiply(partosAnio).setScale(1, RoundingMode.HALF_UP) : null;

        return new Reproduccion(ultimoServicio, partoProbable, diasGestacion, gestando ? celos : 0,
                alPie == null ? null : alPie.vivos(), alPie == null ? null : alPie.parto(), diasLactancia,
                diasDesdeDestete, intervaloDesteteServicio, partos.size(), intervaloPartos, partosAnio,
                promTotales, promVivos, promDestetados, mortalidad, destetadosAnio);
    }

    private static int nz(Integer v) {
        return v == null ? 0 : v;
    }

    private static BigDecimal div(long a, long b, int escala) {
        return BigDecimal.valueOf(a).divide(BigDecimal.valueOf(b), escala, RoundingMode.HALF_UP);
    }
}
