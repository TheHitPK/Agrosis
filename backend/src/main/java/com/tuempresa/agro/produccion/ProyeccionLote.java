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
    public static final String DATO_RETIRO_HUEVO = "retiroHuevoHasta";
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
     * @param huevosEnExistencia huevos que se pueden vender: recogidos fuera del
     *                           retiro − rotos − vendidos
     * @param establecimientoId  finca actual: la del ingreso o el destino del último traslado
     * @param trasladado         hubo algún traslado vigente ({@code ubicacion} es la de ese traslado)
     * @param ultimoTraslado     fecha del último traslado vigente (null = ninguno)
     * @param retiroHuevoHasta   último día en que los huevos no se venden (null = nunca hubo)
     * @param huevosEnRetiro     recogidos (sin los rotos) durante un retiro: se descartan, no se venden
     * @param ventasEnRetiro     ventas de huevos con fecha dentro de un retiro (según los tratamientos anteriores)
     * @param ventasSinAptos     ventas de huevos que solo alcanzaban con huevos del retiro
     * @param ventasEnRetiroCarne ventas de animales con fecha dentro de un retiro de carne (aplicaciones anteriores)
     */
    public record Estado(int inicial, int actual, int muertes, int descartes, int vendidos,
                         BigDecimal pesoPromedioKg, Instant fechaUltimoPeso, BigDecimal alimentoKg, long huevos,
                         LocalDate retiroCarneHasta, BigDecimal kgVendidos, BigDecimal pesoIngresoKg,
                         Instant cerradoEn, long huevosVendidos, long huevosEnExistencia,
                         UUID establecimientoId, boolean trasladado, String ubicacion, Instant ultimoTraslado,
                         LocalDate retiroHuevoHasta, long huevosEnRetiro, Set<UUID> ventasEnRetiro,
                         Set<UUID> ventasSinAptos, Set<UUID> ventasEnRetiroCarne,
                         int separados, BigDecimal kgSeparados) {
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
                // A la misma fecha, primero entran los animales (una venta al destete va en el mismo
                // instante que el ingreso, y el reloj puede darles el mismo registrado_en).
                .sorted(Comparator.comparing(EventoLote::getFecha)
                        .thenComparing(e -> e.getTipo() == EventoLote.Tipo.INGRESO
                                || e.getTipo() == EventoLote.Tipo.INCORPORACION ? 0 : 1)
                        .thenComparing(EventoLote::getRegistradoEn))
                .toList();

        int inicial = 0, actual = 0, muertes = 0, descartes = 0, vendidos = 0;
        long huevos = 0, huevosVendidos = 0, existencia = 0;
        BigDecimal peso = null, pesoIngreso = null, alimento = BigDecimal.ZERO, kgVendidos = BigDecimal.ZERO;
        Instant fechaPeso = null, cerradoEn = null;
        LocalDate retiro = null, retiroHuevo = null;
        // Aptos para la venta; los recogidos en retiro no entran (se descartan).
        long aptos = 0, enRetiro = 0;
        Set<UUID> ventasEnRetiro = new java.util.HashSet<>(), ventasSinAptos = new java.util.HashSet<>();
        Set<UUID> ventasEnRetiroCarne = new java.util.HashSet<>();
        UUID finca = null;
        String ubicacion = null;
        Instant ultimoTraslado = null;
        int separados = 0;
        BigDecimal kgSeparados = BigDecimal.ZERO;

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
                    // Lote nacido de una división: hereda el retiro vigente del lote de origen.
                    retiro = masTarde(retiro, e.dato(DATO_RETIRO_CARNE));
                    retiroHuevo = masTarde(retiroHuevo, e.dato(DATO_RETIRO_HUEVO));
                }
                case INCORPORACION -> {
                    // Peso promedio (actual y de ingreso) ponderado por los animales que había y los que entran.
                    if (e.getKg() != null) {
                        peso = ponderado(peso, actual, e.getKg(), c);
                        pesoIngreso = ponderado(pesoIngreso, inicial, e.getKg(), c);
                        fechaPeso = e.getFecha();
                    }
                    inicial += c;
                    actual += c;
                    cerradoEn = null;
                }
                case DIVISION -> {
                    separados += c;
                    // kg = peso total que se fue (cantidad × peso promedio de ese momento).
                    if (e.getKg() != null) {
                        kgSeparados = kgSeparados.add(e.getKg());
                    } else if (peso != null) {
                        kgSeparados = kgSeparados.add(peso.multiply(BigDecimal.valueOf(c)));
                    }
                }
                case MORTALIDAD -> muertes += c;
                case DESCARTE -> descartes += c;
                case VENTA -> {
                    vendidos += c;
                    // Retiro de carne vigente ese día según las aplicaciones anteriores.
                    if (retiro != null && !e.getFecha().atZone(AnimalService.ZONA).toLocalDate().isAfter(retiro)) {
                        ventasEnRetiroCarne.add(e.getId());
                    }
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
                    long sanos = c - (rotos == null ? 0 : (long) Double.parseDouble(rotos));
                    existencia += sanos;
                    LocalDate dia = e.getFecha().atZone(AnimalService.ZONA).toLocalDate();
                    if (retiroHuevo != null && !dia.isAfter(retiroHuevo)) {
                        enRetiro += sanos;
                    } else {
                        aptos += sanos;
                    }
                }
                case VENTA_HUEVOS -> {
                    huevosVendidos += c;
                    existencia -= c;
                    if (existencia < 0) {
                        throw new SaldoNegativo("El " + e.getFecha().atZone(AnimalService.ZONA).toLocalDate()
                                + " se venden más huevos de los recogidos (faltan " + (-existencia) + ")");
                    }
                    // Un tratamiento cargado después puede dejar una venta vieja en
                    // retiro o sin huevos aptos: se marca (la valida quien registra) y
                    // no se arrastra.
                    LocalDate dia = e.getFecha().atZone(AnimalService.ZONA).toLocalDate();
                    if (retiroHuevo != null && !dia.isAfter(retiroHuevo)) {
                        ventasEnRetiro.add(e.getId());
                    }
                    aptos -= c;
                    if (aptos < 0) {
                        ventasSinAptos.add(e.getId());
                        aptos = 0;
                    }
                }
                case VACUNACION, TRATAMIENTO -> {
                    retiro = masTarde(retiro, e.dato(DATO_RETIRO_CARNE));
                    retiroHuevo = masTarde(retiroHuevo, e.dato(DATO_RETIRO_HUEVO));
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
        // Lote nuevo de una división anulada: su ingreso quedó anulado y el lote, cerrado y en cero.
        if (cerradoEn == null) {
            cerradoEn = historial.stream()
                    .filter(e -> e.getTipo() == EventoLote.Tipo.INGRESO && anulados.contains(e.getId().toString()))
                    .map(EventoLote::getFecha).findFirst().orElse(null);
        }
        return new Estado(inicial, actual, muertes, descartes, vendidos,
                peso == null ? null : peso.setScale(3, RoundingMode.HALF_UP), fechaPeso,
                alimento.setScale(2, RoundingMode.HALF_UP), huevos, retiro,
                kgVendidos.setScale(3, RoundingMode.HALF_UP), pesoIngreso, cerradoEn, huevosVendidos, aptos,
                finca, ultimoTraslado != null, ubicacion, ultimoTraslado, retiroHuevo, enRetiro, ventasEnRetiro,
                ventasSinAptos, ventasEnRetiroCarne, separados, kgSeparados.setScale(3, RoundingMode.HALF_UP));
    }

    /** Peso promedio conocido a esa fecha (para el INGRESO del lote nuevo de una división). */
    public static BigDecimal pesoAl(List<EventoLote> historial, Instant fecha) {
        // Las anulaciones valen siempre; el resto, solo lo ocurrido hasta esa fecha
        // (así las incorporaciones entran ponderadas, como en el estado).
        return calcular(historial.stream()
                .filter(e -> e.getTipo() == EventoLote.Tipo.ANULACION || !e.getFecha().isAfter(fecha))
                .toList()).pesoPromedioKg();
    }

    /** Promedio de dos grupos; sin peso conocido en el primero, manda el del segundo. */
    static BigDecimal ponderado(BigDecimal pesoA, int cantidadA, BigDecimal pesoB, int cantidadB) {
        if (pesoA == null || cantidadA <= 0) {
            return pesoB;
        }
        return pesoA.multiply(BigDecimal.valueOf(cantidadA)).add(pesoB.multiply(BigDecimal.valueOf(cantidadB)))
                .divide(BigDecimal.valueOf((long) cantidadA + cantidadB), 3, RoundingMode.HALF_UP);
    }

    private static LocalDate masTarde(LocalDate actual, String hasta) {
        if (hasta == null) {
            return actual;
        }
        LocalDate d = LocalDate.parse(hasta);
        return actual == null || d.isAfter(actual) ? d : actual;
    }

    public static Estado aplicar(Lote lote, List<EventoLote> historial) {
        Estado e = calcular(historial);
        lote.proyectar(e);
        return e;
    }
}
