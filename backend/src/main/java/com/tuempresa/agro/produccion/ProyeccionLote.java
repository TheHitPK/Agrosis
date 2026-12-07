package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

/**
 * Estado del lote derivado del historial completo, como {@link ProyeccionAnimal}:
 * se recalcula entero en cada evento para que un registro offline con fecha
 * anterior deje el estado correcto.
 */
public final class ProyeccionLote {

    public static final String DATO_EVENTO_ANULADO = "eventoId";
    public static final String DATO_RETIRO_CARNE = "retiroCarneHasta";
    public static final String DATO_DESTINO = ProyeccionAnimal.DATO_DESTINO;
    public static final String DATO_ORIGEN = ProyeccionAnimal.DATO_ORIGEN;
    public static final String DATO_UBICACION = "ubicacion";

    private ProyeccionLote() {
    }

    /**
     * @param kgVendidos      peso total que salió vendido (si la venta no trae
     *                        kg, cantidad × último peso promedio conocido)
     * @param pesoIngresoKg   peso promedio por animal al ingresar (puede faltar)
     * @param cerradoEn       fecha en que el lote quedó en cero (null = activo)
     * @param huevosEnExistencia recogidos − rotos − vendidos
     * @param establecimientoId  finca actual: la del ingreso o el destino del último traslado
     * @param trasladado         hubo algún traslado vigente ({@code ubicacion} es la de ese traslado)
     * @param ultimoTraslado     fecha del último traslado vigente (null = ninguno)
     */
    public record Estado(int inicial, int actual, int muertes, int descartes, int vendidos,
                         BigDecimal pesoPromedioKg, Instant fechaUltimoPeso, BigDecimal alimentoKg, long huevos,
                         LocalDate retiroCarneHasta, BigDecimal kgVendidos, BigDecimal pesoIngresoKg,
                         Instant cerradoEn, long huevosVendidos, long huevosEnExistencia,
                         UUID establecimientoId, boolean trasladado, String ubicacion, Instant ultimoTraslado) {
    }

    /** Una salida dejaría el lote con animales negativos en esa fecha. */
    public static final class SaldoNegativo extends RuntimeException {
        public SaldoNegativo(String mensaje) {
            super(mensaje);
        }
    }

    public static Set<String> anulados(List<EventoLote> historial) {
        return historial.stream()
                .filter(e -> e.getTipo() == EventoLote.Tipo.ANULACION)
                .map(e -> e.dato(DATO_EVENTO_ANULADO))
                .filter(Objects::nonNull)
                .collect(Collectors.toSet());
    }

    /** Calcula el estado; lanza {@link SaldoNegativo} si alguna salida deja el lote por debajo de cero. */
    public static Estado calcular(List<EventoLote> historial) {
        Set<String> anulados = anulados(historial);
        List<EventoLote> vigentes = historial.stream()
                .filter(e -> e.getTipo() != EventoLote.Tipo.ANULACION && !anulados.contains(e.getId().toString()))
                .sorted(Comparator.comparing(EventoLote::getFecha).thenComparing(EventoLote::getRegistradoEn))
                .toList();

        int inicial = 0, actual = 0, muertes = 0, descartes = 0, vendidos = 0;
        long huevos = 0, huevosVendidos = 0, existencia = 0;
        BigDecimal peso = null, pesoIngreso = null, alimento = BigDecimal.ZERO, kgVendidos = BigDecimal.ZERO;
        Instant fechaPeso = null, cerradoEn = null;
        LocalDate retiro = null;
        UUID finca = null;
        String ubicacion = null;
        Instant ultimoTraslado = null;

        for (EventoLote e : vigentes) {
            int c = e.getCantidad() == null ? 0 : e.getCantidad();
            switch (e.getTipo()) {
                case INGRESO -> {
                    inicial += c;
                    actual += c;
                    finca = e.getEstablecimientoId();
                    if (e.getKg() != null) {
                        pesoIngreso = e.getKg();
                        peso = e.getKg();
                        fechaPeso = e.getFecha();
                    }
                }
                case MORTALIDAD -> muertes += c;
                case DESCARTE -> descartes += c;
                case VENTA -> {
                    vendidos += c;
                    if (e.getKg() != null) {
                        kgVendidos = kgVendidos.add(e.getKg());
                    } else if (peso != null) {
                        kgVendidos = kgVendidos.add(peso.multiply(BigDecimal.valueOf(c)));
                    }
                }
                case PESADA -> {
                    peso = e.getKg();
                    fechaPeso = e.getFecha();
                }
                case ALIMENTO -> alimento = alimento.add(e.getKg());
                case PRODUCCION_HUEVOS -> {
                    huevos += c;
                    String rotos = e.dato("rotos");
                    existencia += c - (rotos == null ? 0 : (long) Double.parseDouble(rotos));
                }
                case VENTA_HUEVOS -> {
                    huevosVendidos += c;
                    existencia -= c;
                    if (existencia < 0) {
                        throw new SaldoNegativo("El " + e.getFecha().atZone(AnimalService.ZONA).toLocalDate()
                                + " se venden más huevos de los recogidos (faltan " + (-existencia) + ")");
                    }
                }
                case VACUNACION, TRATAMIENTO -> {
                    String hasta = e.dato(DATO_RETIRO_CARNE);
                    if (hasta != null) {
                        LocalDate d = LocalDate.parse(hasta);
                        if (retiro == null || d.isAfter(retiro)) {
                            retiro = d;
                        }
                    }
                }
                case TRASLADO -> {
                    finca = UUID.fromString(e.dato(DATO_DESTINO));
                    ubicacion = e.dato(DATO_UBICACION);
                    ultimoTraslado = e.getFecha();
                }
                default -> {
                    // OBSERVACION: no cambia el estado.
                }
            }
            if (e.getTipo().esSalida()) {
                actual -= c;
                if (actual < 0) {
                    throw new SaldoNegativo("El " + e.getFecha().atZone(AnimalService.ZONA).toLocalDate()
                            + " el lote quedaría con " + actual + " animales: salen más de los que hay");
                }
                cerradoEn = actual == 0 ? e.getFecha() : null;
            }
        }
        return new Estado(inicial, actual, muertes, descartes, vendidos,
                peso == null ? null : peso.setScale(3, RoundingMode.HALF_UP), fechaPeso,
                alimento.setScale(2, RoundingMode.HALF_UP), huevos, retiro,
                kgVendidos.setScale(3, RoundingMode.HALF_UP), pesoIngreso, cerradoEn, huevosVendidos, existencia,
                finca, ultimoTraslado != null, ubicacion, ultimoTraslado);
    }

    public static Estado aplicar(Lote lote, List<EventoLote> historial) {
        Estado e = calcular(historial);
        lote.proyectar(e);
        return e;
    }
}
