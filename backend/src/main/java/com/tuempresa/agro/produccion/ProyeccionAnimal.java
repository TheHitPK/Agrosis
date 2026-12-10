package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import com.tuempresa.agro.produccion.EventoAnimal.Tipo;

/**
 * Deriva el estado actual de un animal a partir de su historial de eventos.
 *
 * <p>Siempre se recalcula desde cero sobre todos los eventos (ordenados por
 * fecha), nunca de forma incremental: así un evento que llega tarde desde un
 * dispositivo offline, con fecha anterior a otros, deja el estado correcto.
 */
public final class ProyeccionAnimal {

    public static final String DATO_RODEO = "rodeoId";
    public static final String DATO_RESULTADO = "resultado";
    public static final String DATO_EVENTO_ANULADO = "eventoId";
    /** En INGRESO: partos que la hembra tuvo antes de llegar (inventario inicial / compra). */
    public static final String DATO_PARTOS_PREVIOS = "partosPrevios";
    /** En aplicaciones sanitarias: último día de retiro (yyyy-MM-dd), calculado al registrar. */
    public static final String DATO_RETIRO_CARNE = "retiroCarneHasta";
    public static final String DATO_RETIRO_LECHE = "retiroLecheHasta";
    /** En REVISION. */
    public static final String DATO_CONDICION = "condicionCorporal";
    public static final String DATO_APETITO = "apetito";
    /** En SERVICIO: el toro (animal) que sirvió. */
    public static final String DATO_TORO = "toroId";
    /** En TRASLADO: finca de destino, finca de origen (la pone el backend) y traslado que agrupa a varios. */
    public static final String DATO_DESTINO = "destinoId";
    public static final String DATO_ORIGEN = "origenId";
    public static final String DATO_TRASLADO = "trasladoId";

    /** Estado mutable usado solo durante el cálculo. */
    public static final class Estado {
        /** Finca actual: la del alta y luego la del último traslado. */
        UUID establecimientoId;
        UUID rodeoId;
        Animal.Estado estado = Animal.Estado.ACTIVO;
        Instant fechaBaja;
        BigDecimal pesoKg;
        Instant fechaPeso;
        Animal.EstadoReproductivo estadoReproductivo;
        int partos;
        Instant fechaUltimoParto;
        boolean destetado;
        LocalDate retiroCarneHasta;
        LocalDate retiroLecheHasta;
        BigDecimal condicionCorporal;
        Animal.Apetito apetito;
        Instant fechaUltimaRevision;
    }

    private ProyeccionAnimal() {
    }

    public static void aplicar(Animal animal, List<EventoAnimal> eventos) {
        animal.aplicarProyeccion(calcular(eventos));
    }

    public static Estado calcular(List<EventoAnimal> eventos) {
        Set<String> anulados = eventos.stream()
                .filter(e -> e.getTipo() == Tipo.ANULACION)
                .map(e -> e.dato(DATO_EVENTO_ANULADO))
                .collect(Collectors.toSet());

        Estado s = new Estado();
        eventos.stream()
                .filter(e -> e.getTipo() != Tipo.ANULACION && !anulados.contains(e.getId().toString()))
                .sorted(Comparator.comparing(EventoAnimal::getFecha).thenComparing(EventoAnimal::getRegistradoEn))
                .forEach(e -> aplicarEvento(s, e));
        return s;
    }

    private static void aplicarEvento(Estado s, EventoAnimal e) {
        if (e.getPesoKg() != null) {
            s.pesoKg = e.getPesoKg();
            s.fechaPeso = e.getFecha();
        }
        if (e.getTipo().deAlta()) {
            s.establecimientoId = e.getEstablecimientoId();
        }
        switch (e.getTipo()) {
            case TRASLADO -> {
                // En la finca nueva entra al rodeo indicado o a ninguno (los rodeos son de cada finca).
                s.establecimientoId = UUID.fromString(e.dato(DATO_DESTINO));
                String rodeo = e.dato(DATO_RODEO);
                s.rodeoId = rodeo == null ? null : UUID.fromString(rodeo);
            }
            case NACIMIENTO, INGRESO, CAMBIO_RODEO -> {
                String rodeo = e.dato(DATO_RODEO);
                if (rodeo != null || e.getTipo() == Tipo.CAMBIO_RODEO) {
                    s.rodeoId = rodeo == null ? null : UUID.fromString(rodeo);
                }
                String previos = e.dato(DATO_PARTOS_PREVIOS);
                if (previos != null) {
                    s.partos += Integer.parseInt(previos);
                }
            }
            case SERVICIO -> {
                if (s.estadoReproductivo != Animal.EstadoReproductivo.PRENADA) {
                    s.estadoReproductivo = Animal.EstadoReproductivo.SERVIDA;
                }
            }
            case DIAGNOSTICO_PRENEZ -> s.estadoReproductivo =
                    "PRENADA".equals(e.dato(DATO_RESULTADO))
                            ? Animal.EstadoReproductivo.PRENADA
                            : Animal.EstadoReproductivo.VACIA;
            case PARTO -> {
                s.partos++;
                s.fechaUltimoParto = e.getFecha();
                s.estadoReproductivo = Animal.EstadoReproductivo.VACIA;
            }
            case DESTETE -> s.destetado = true;
            case VENTA -> baja(s, Animal.Estado.VENDIDO, e.getFecha());
            case MUERTE -> baja(s, Animal.Estado.MUERTO, e.getFecha());
            case VACUNACION, DESPARASITACION, TRATAMIENTO -> {
                // Varios productos pueden solaparse: manda el retiro que termina más tarde.
                s.retiroCarneHasta = masTarde(s.retiroCarneHasta, fecha(e.dato(DATO_RETIRO_CARNE)));
                s.retiroLecheHasta = masTarde(s.retiroLecheHasta, fecha(e.dato(DATO_RETIRO_LECHE)));
            }
            case REVISION -> {
                s.fechaUltimaRevision = e.getFecha();
                String cc = e.dato(DATO_CONDICION);
                if (cc != null) {
                    s.condicionCorporal = new BigDecimal(cc).setScale(1, RoundingMode.HALF_UP);
                }
                String apetito = e.dato(DATO_APETITO);
                if (apetito != null) {
                    s.apetito = Animal.Apetito.valueOf(apetito);
                }
            }
            case PESADA, OBSERVACION, ANULACION, DESTETE_CAMADA -> {
                // PESADA ya se aplicó arriba; el resto no cambia el estado.
            }
        }
    }

    private static LocalDate fecha(String iso) {
        return iso == null ? null : LocalDate.parse(iso);
    }

    private static LocalDate masTarde(LocalDate a, LocalDate b) {
        if (a == null) {
            return b;
        }
        return b == null || a.isAfter(b) ? a : b;
    }

    private static void baja(Estado s, Animal.Estado estado, Instant fecha) {
        s.estado = estado;
        s.fechaBaja = fecha;
    }
}
