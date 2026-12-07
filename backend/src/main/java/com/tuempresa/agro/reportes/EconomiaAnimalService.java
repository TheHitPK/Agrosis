package com.tuempresa.agro.reportes;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.finanzas.CategoriaGasto;
import com.tuempresa.agro.produccion.Animal;
import com.tuempresa.agro.produccion.AnimalRepository;
import com.tuempresa.agro.produccion.CategoriaBovina;
import com.tuempresa.agro.produccion.Especie;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;
import com.tuempresa.agro.reportes.EconomiaDtos.CostoInicialRequest;
import com.tuempresa.agro.reportes.EconomiaDtos.EconomiaAnimal;
import com.tuempresa.agro.reportes.EconomiaDtos.EconomiaHato;
import com.tuempresa.agro.reportes.EconomiaDtos.OrigenValor;
import com.tuempresa.agro.reportes.EconomiaDtos.PrecioKg;
import com.tuempresa.agro.reportes.EconomiaDtos.PrecioKgRequest;
import com.tuempresa.agro.reportes.EconomiaDtos.Rubro;
import com.tuempresa.agro.reportes.EconomiaDtos.Totales;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Costo y ganancia por animal.
 *
 * <p>Costo = costo inicial (compra o inventario) + sanidad aplicada (costo del
 * botiquín en cada aplicación) + su parte de los gastos de la finca. Los gastos
 * de cada mes se reparten entre los animales según los días que estuvieron en
 * la finca ese mes. No se reparten las facturas de MEDICAMENTOS (ya se cargan
 * al animal al aplicarlos) ni de COMPRA_ANIMALES (es el costo inicial), para no
 * contar dos veces. Los gastos generales (sin finca) tampoco: son de la empresa.
 *
 * <p>Valor = precio real de venta, o peso actual × precio de referencia del kilo
 * de su categoría (o el GENERAL).
 */
@Service
public class EconomiaAnimalService {

    static final String GENERAL = "GENERAL";

    private final AccesoEstablecimiento acceso;
    private final AnimalRepository animales;
    private final JdbcClient jdbc;

    public EconomiaAnimalService(AccesoEstablecimiento acceso, AnimalRepository animales, JdbcClient jdbc) {
        this.acceso = acceso;
        this.animales = animales;
        this.jdbc = jdbc;
    }

    // ------------------------------------------------------------------
    // Consultas
    // ------------------------------------------------------------------

    @Transactional(readOnly = true)
    public EconomiaHato hato(UUID establecimientoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        Calculo c = calcular(u.clienteId(), establecimientoId);

        List<EconomiaAnimal> filas = new ArrayList<>();
        for (Animal a : c.animales) {
            filas.add(c.economia(a, false));
        }
        // Activos primero; dentro, los de datos completos antes: sin costo inicial la ganancia sale inflada.
        filas.sort(Comparator.comparing((EconomiaAnimal e) -> e.estado() != Animal.Estado.ACTIVO)
                .thenComparing(e -> !e.avisos().isEmpty())
                .thenComparing(EconomiaAnimal::gananciaUsd, Comparator.nullsLast(Comparator.reverseOrder())));
        return new EconomiaHato(
                totales(filas.stream().filter(e -> e.estado() == Animal.Estado.ACTIVO).toList()),
                totales(filas.stream().filter(e -> e.estado() != Animal.Estado.ACTIVO).toList()),
                usd(c.sinRepartir), precios(u.clienteId()), filas);
    }

    @Transactional(readOnly = true)
    public EconomiaAnimal animal(UUID animalId) {
        Animal a = buscar(animalId);
        acceso.verificarLectura(a.getEstablecimientoId());
        return calcular(a.getClienteId(), a.getEstablecimientoId()).economia(a, true);
    }

    @Transactional
    public EconomiaAnimal fijarCostoInicial(UUID animalId, CostoInicialRequest r) {
        Animal a = buscar(animalId);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (a.getOrigen() == Animal.Origen.NACIMIENTO && r.costoUsd() != null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Un animal nacido en la finca no tiene precio de compra");
        }
        a.fijarCostoInicial(r.costoUsd());
        animales.flush();
        return calcular(a.getClienteId(), a.getEstablecimientoId()).economia(a, true);
    }

    // ------------------------------------------------------------------
    // Precios de referencia
    // ------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<PrecioKg> precios(UUID clienteId) {
        Map<String, BigDecimal> porCategoria = preciosPorCategoria(clienteId);
        List<PrecioKg> lista = new ArrayList<>();
        lista.add(new PrecioKg(GENERAL, "General (las demás)", porCategoria.get(GENERAL)));
        for (CategoriaBovina c : CategoriaBovina.values()) {
            lista.add(new PrecioKg(c.name(), c.etiqueta(), porCategoria.get(c.name())));
        }
        return lista;
    }

    @Transactional
    public List<PrecioKg> guardarPrecios(List<PrecioKgRequest> precios) {
        UsuarioActual u = UsuarioActual.requerido();
        for (PrecioKgRequest p : precios) {
            if (p.usdKg() == null) {
                jdbc.sql("DELETE FROM precio_referencia WHERE cliente_id = :c AND categoria = :cat")
                        .param("c", u.clienteId()).param("cat", p.categoria()).update();
            } else {
                jdbc.sql("""
                        INSERT INTO precio_referencia (cliente_id, categoria, usd_kg, actualizado_por)
                        VALUES (:c, :cat, :usd, :u)
                        ON CONFLICT (cliente_id, categoria)
                        DO UPDATE SET usd_kg = EXCLUDED.usd_kg, actualizado_en = now(),
                                      actualizado_por = EXCLUDED.actualizado_por
                        """)
                        .param("c", u.clienteId()).param("cat", p.categoria())
                        .param("usd", p.usdKg().setScale(3, RoundingMode.HALF_UP)).param("u", u.id()).update();
            }
        }
        return precios(u.clienteId());
    }

    private Map<String, BigDecimal> preciosPorCategoria(UUID clienteId) {
        Map<String, BigDecimal> m = new HashMap<>();
        jdbc.sql("SELECT categoria, usd_kg FROM precio_referencia WHERE cliente_id = :c")
                .param("c", clienteId)
                .query((rs, i) -> m.put(rs.getString(1), rs.getBigDecimal(2)))
                .list();
        return m;
    }

    // ------------------------------------------------------------------
    // Cálculo
    // ------------------------------------------------------------------

    /**
     * Cálculo de la finca con el costo completo de sus animales: si alguno llegó
     * trasladado de otra finca propia, se le suma su parte de los gastos de allá
     * por los días que estuvo.
     */
    private Calculo calcular(UUID clienteId, UUID establecimientoId) {
        Map<UUID, List<Traslado>> traslados = traslados(clienteId);
        Calculo c = reparto(clienteId, establecimientoId, traslados);
        Set<UUID> otras = new HashSet<>();
        for (Animal a : c.animales) {
            c.tramos(a).forEach(t -> otras.add(t.finca()));
        }
        otras.remove(establecimientoId);
        for (UUID otra : otras) {
            Calculo o = reparto(clienteId, otra, traslados);
            for (Animal a : c.animales) {
                Map<CategoriaGasto, BigDecimal> alla = o.parte.get(a.getId());
                if (alla != null) {
                    Map<CategoriaGasto, BigDecimal> suya =
                            c.parte.computeIfAbsent(a.getId(), k -> new EnumMap<>(CategoriaGasto.class));
                    alla.forEach((cat, monto) -> suya.merge(cat, monto, BigDecimal::add));
                }
            }
        }
        return c;
    }

    /** Traslados vigentes (no anulados) del cliente, por animal y en orden. */
    private Map<UUID, List<Traslado>> traslados(UUID clienteId) {
        Map<UUID, List<Traslado>> m = new HashMap<>();
        jdbc.sql("""
                SELECT e.animal_id, e.fecha, e.datos ->> 'destinoId'
                FROM evento_animal e
                WHERE e.cliente_id = :c AND e.tipo = 'TRASLADO'
                  AND NOT EXISTS (SELECT 1 FROM evento_animal x
                                  WHERE x.cliente_id = e.cliente_id AND x.animal_id = e.animal_id
                                    AND x.tipo = 'ANULACION' AND x.datos ->> 'eventoId' = e.id::text)
                ORDER BY e.fecha, e.registrado_en
                """).param("c", clienteId)
                .query((rs, i) -> m.computeIfAbsent(rs.getObject(1, UUID.class), k -> new ArrayList<>())
                        .add(new Traslado(dia(rs.getObject(2, OffsetDateTime.class).toInstant()),
                                UUID.fromString(rs.getString(3)))))
                .list();
        return m;
    }

    /**
     * Animales que pasaron días en la finca: los que están hoy y los que se
     * trasladaron desde o hacia ella.
     */
    private static final String PRESENTES = """
            (SELECT id FROM animal WHERE cliente_id = :c AND establecimiento_id = :f
             UNION
             SELECT animal_id FROM evento_animal
             WHERE cliente_id = :c AND tipo = 'TRASLADO'
               AND (datos ->> 'destinoId' = :fs OR datos ->> 'origenId' = :fs))""";

    /** Reparto de los gastos de una finca entre los animales que estuvieron en ella. */
    private Calculo reparto(UUID clienteId, UUID establecimientoId, Map<UUID, List<Traslado>> traslados) {
        LocalDate hoy = LocalDate.now(Periodo.ZONA);
        Calculo c = new Calculo(hoy, preciosPorCategoria(clienteId), establecimientoId, traslados);
        c.animales = animales.findByClienteIdAndEstablecimientoIdOrderByIdentificacion(clienteId, establecimientoId);
        Set<UUID> actuales = new HashSet<>();
        c.animales.forEach(a -> actuales.add(a.getId()));
        List<UUID> movidos = jdbc.sql("SELECT DISTINCT x.id FROM " + PRESENTES + " AS x(id)")
                .param("c", clienteId).param("f", establecimientoId).param("fs", establecimientoId.toString())
                .query(UUID.class).list().stream().filter(id -> !actuales.contains(id)).toList();
        c.presentes = new ArrayList<>(c.animales);
        if (!movidos.isEmpty()) {
            c.presentes.addAll(animales.findByClienteIdAndIdIn(clienteId, movidos));
        }

        // Alta de cada animal (nacimiento o ingreso) y la finca donde fue.
        jdbc.sql("""
                SELECT DISTINCT ON (animal_id) animal_id, fecha, establecimiento_id FROM evento_animal
                WHERE cliente_id = :c AND tipo IN ('NACIMIENTO', 'INGRESO') AND animal_id IN\s""" + PRESENTES + """

                ORDER BY animal_id, fecha
                """).param("c", clienteId).param("f", establecimientoId).param("fs", establecimientoId.toString())
                .query((rs, i) -> {
                    UUID id = rs.getObject(1, UUID.class);
                    c.alta.put(id, dia(rs.getObject(2, OffsetDateTime.class).toInstant()));
                    c.fincaAlta.put(id, rs.getObject(3, UUID.class));
                    return id;
                })
                .list();

        // Historial de rodeos (mismas reglas que ProyeccionAnimal): el alta con rodeo, cada cambio
        // de rodeo y cada traslado (que deja el rodeo de destino o ninguno). Sin los anulados.
        jdbc.sql("""
                SELECT e.animal_id, e.fecha, e.datos ->> 'rodeoId'
                FROM evento_animal e
                WHERE e.cliente_id = :c AND e.animal_id IN\s""" + PRESENTES + """

                  AND (e.tipo IN ('CAMBIO_RODEO', 'TRASLADO')
                       OR (e.tipo IN ('NACIMIENTO', 'INGRESO') AND e.datos ->> 'rodeoId' IS NOT NULL))
                  AND NOT EXISTS (SELECT 1 FROM evento_animal x
                                  WHERE x.cliente_id = e.cliente_id AND x.animal_id = e.animal_id
                                    AND x.tipo = 'ANULACION' AND x.datos ->> 'eventoId' = e.id::text)
                ORDER BY e.fecha, e.registrado_en
                """).param("c", clienteId).param("f", establecimientoId).param("fs", establecimientoId.toString())
                .query((rs, i) -> {
                    String rodeo = rs.getString(3);
                    return c.rodeos.computeIfAbsent(rs.getObject(1, UUID.class), k -> new ArrayList<>())
                            .add(new EnRodeo(dia(rs.getObject(2, OffsetDateTime.class).toInstant()),
                                    rodeo == null ? null : UUID.fromString(rodeo)));
                })
                .list();

        // Sanidad aplicada (sin las aplicaciones anuladas), en cualquier finca: es del animal.
        jdbc.sql("""
                SELECT e.animal_id, sum((e.datos ->> 'costoUsd')::numeric)
                FROM evento_animal e
                WHERE e.cliente_id = :c AND e.animal_id IN\s""" + PRESENTES + """

                  AND e.tipo IN ('VACUNACION', 'DESPARASITACION', 'TRATAMIENTO') AND e.datos ->> 'costoUsd' IS NOT NULL
                  AND NOT EXISTS (SELECT 1 FROM evento_animal x
                                  WHERE x.cliente_id = e.cliente_id AND x.animal_id = e.animal_id
                                    AND x.tipo = 'ANULACION' AND x.datos ->> 'eventoId' = e.id::text)
                GROUP BY e.animal_id
                """).param("c", clienteId).param("f", establecimientoId).param("fs", establecimientoId.toString())
                .query((rs, i) -> c.sanidad.put(rs.getObject(1, UUID.class), rs.getBigDecimal(2)))
                .list();

        // Precio de la venta vigente (la última no anulada).
        jdbc.sql("""
                SELECT DISTINCT ON (e.animal_id) e.animal_id, (e.datos ->> 'precioUsd')::numeric
                FROM evento_animal e
                WHERE e.cliente_id = :c AND e.animal_id IN\s""" + PRESENTES + """

                  AND e.tipo = 'VENTA'
                  AND NOT EXISTS (SELECT 1 FROM evento_animal x
                                  WHERE x.cliente_id = e.cliente_id AND x.animal_id = e.animal_id
                                    AND x.tipo = 'ANULACION' AND x.datos ->> 'eventoId' = e.id::text)
                ORDER BY e.animal_id, e.fecha DESC
                """).param("c", clienteId).param("f", establecimientoId).param("fs", establecimientoId.toString())
                .query((rs, i) -> {
                    BigDecimal precio = rs.getBigDecimal(2);
                    if (precio != null) {
                        c.venta.put(rs.getObject(1, UUID.class), precio);
                    }
                    return precio;
                })
                .list();

        // Gastos de la finca por mes, destino y categoría. Lo imputado a un lote es de ese lote
        // (cerdos, aves), no del hato; lo imputado a un activo sigue siendo gasto general de la finca.
        jdbc.sql("""
                SELECT date_trunc('month', c.fecha)::date AS mes, i.categoria, i.rodeo_id, i.animal_id,
                       sum(i.monto_usd)
                FROM comprobante c JOIN item_comprobante i ON i.comprobante_id = c.id
                WHERE c.cliente_id = :c AND c.establecimiento_id = :f
                  AND c.tipo = 'COMPRA' AND c.estado = 'REGISTRADO'
                  AND i.categoria NOT IN ('MEDICAMENTOS', 'COMPRA_ANIMALES')
                  AND i.lote_id IS NULL
                GROUP BY 1, 2, 3, 4
                """).param("c", clienteId).param("f", establecimientoId)
                .query((rs, i) -> {
                    LocalDate mes = rs.getObject(1, LocalDate.class);
                    CategoriaGasto cat = CategoriaGasto.valueOf(rs.getString(2));
                    UUID rodeo = rs.getObject(3, UUID.class);
                    UUID animal = rs.getObject(4, UUID.class);
                    BigDecimal monto = rs.getBigDecimal(5);
                    if (animal != null) {
                        c.directo(animal, cat, monto);
                    } else {
                        c.porMes.computeIfAbsent(mes, k -> new LinkedHashMap<>())
                                .computeIfAbsent(rodeo == null ? FINCA : rodeo, k -> new EnumMap<>(CategoriaGasto.class))
                                .merge(cat, monto, BigDecimal::add);
                    }
                    return mes;
                })
                .list();

        c.repartir();
        return c;
    }

    /** Clave de los gastos de toda la finca (sin rodeo) en {@link Calculo#porMes}. */
    private static final UUID FINCA = new UUID(0, 0);

    /** Traslado vigente de un animal: desde ese día está en {@code destino}. */
    private record Traslado(LocalDate dia, UUID destino) {
    }

    /** Días [desde, hasta) que un animal pasó en una finca. */
    private record Tramo(UUID finca, LocalDate desde, LocalDate hastaExcl) {
    }

    /** Desde ese día el animal está en {@code rodeo} (null = sin rodeo). */
    private record EnRodeo(LocalDate dia, UUID rodeo) {
    }

    /** Estado intermedio del cálculo de una finca. */
    private static final class Calculo {
        final LocalDate hoy;
        final Map<String, BigDecimal> precios;
        final UUID finca;
        final Map<UUID, List<Traslado>> traslados;
        /** Los que están hoy en la finca (los que se listan). */
        List<Animal> animales = List.of();
        /** Los que pasaron días en la finca: los de hoy y los que se fueron trasladados. */
        List<Animal> presentes = List.of();
        final Map<UUID, LocalDate> alta = new HashMap<>();
        final Map<UUID, UUID> fincaAlta = new HashMap<>();
        final Map<UUID, BigDecimal> sanidad = new HashMap<>();
        final Map<UUID, BigDecimal> venta = new HashMap<>();
        /** Cambios de rodeo de cada animal, en orden. */
        final Map<UUID, List<EnRodeo>> rodeos = new HashMap<>();
        /** Parte de los gastos de cada animal, por categoría (sin redondear). */
        final Map<UUID, Map<CategoriaGasto, BigDecimal>> parte = new HashMap<>();
        /** Gastos a repartir: mes → rodeo (o {@link #FINCA}) → categoría. */
        final Map<LocalDate, Map<UUID, Map<CategoriaGasto, BigDecimal>>> porMes = new LinkedHashMap<>();
        BigDecimal sinRepartir = BigDecimal.ZERO;

        Calculo(LocalDate hoy, Map<String, BigDecimal> precios, UUID finca, Map<UUID, List<Traslado>> traslados) {
            this.hoy = hoy;
            this.precios = precios;
            this.finca = finca;
            this.traslados = traslados;
        }

        /** Por dónde pasó el animal: la finca del alta y después cada traslado (el día del traslado ya es del destino). */
        List<Tramo> tramos(Animal a) {
            List<Tramo> tramos = new ArrayList<>();
            UUID donde = fincaAlta.getOrDefault(a.getId(), a.getEstablecimientoId());
            LocalDate desde = desde(a);
            for (Traslado t : traslados.getOrDefault(a.getId(), List.of())) {
                tramos.add(new Tramo(donde, desde, t.dia()));
                donde = t.destino();
                desde = t.dia();
            }
            tramos.add(new Tramo(donde, desde, hastaExcl(a)));
            return tramos;
        }

        /** Días del animal en la finca: desde el alta hasta la baja (o hasta hoy, incluido). */
        LocalDate desde(Animal a) {
            return alta.getOrDefault(a.getId(), hoy);
        }

        LocalDate hastaExcl(Animal a) {
            return a.getFechaBaja() != null ? dia(a.getFechaBaja()).plusDays(1) : hoy.plusDays(1);
        }

        /** Gasto imputado a un animal: es todo suyo. */
        void directo(UUID animalId, CategoriaGasto cat, BigDecimal monto) {
            if (presentes.stream().noneMatch(a -> a.getId().equals(animalId))) {
                sinRepartir = sinRepartir.add(monto); // ya no está en esta finca
                return;
            }
            parte.computeIfAbsent(animalId, k -> new EnumMap<>(CategoriaGasto.class)).merge(cat, monto, BigDecimal::add);
        }

        /** Días [desde, hasta) que el animal pasó en {@code rodeoId}, según su historial de rodeos. */
        List<Tramo> enRodeo(Animal a, UUID rodeoId) {
            List<Tramo> tramos = new ArrayList<>();
            UUID actual = null;
            LocalDate desde = desde(a);
            for (EnRodeo r : rodeos.getOrDefault(a.getId(), List.of())) {
                LocalDate dia = r.dia().isBefore(desde(a)) ? desde(a) : r.dia();
                if (rodeoId.equals(actual) && dia.isAfter(desde)) {
                    tramos.add(new Tramo(rodeoId, desde, dia));
                }
                actual = r.rodeo();
                desde = dia;
            }
            if (rodeoId.equals(actual)) {
                tramos.add(new Tramo(rodeoId, desde, hastaExcl(a)));
            }
            return tramos;
        }

        /**
         * Reparte cada mes por días-animal: lo de la finca entre todo el hato y lo
         * de un rodeo entre los animales que estuvieron en ese rodeo ese mes, por
         * los días que estuvieron (historial de rodeos).
         */
        void repartir() {
            porMes.forEach((mes, porDestino) -> porDestino.forEach((destino, porCategoria) ->
                    repartir(mes, porCategoria, destino.equals(FINCA) ? null : destino)));
        }

        private void repartir(LocalDate mes, Map<CategoriaGasto, BigDecimal> porCategoria, UUID rodeoId) {
            LocalDate finMes = mes.plusMonths(1);
            Map<UUID, Long> dias = new HashMap<>();
            long total = 0;
            for (Animal a : presentes) {
                List<Tramo> enRodeo = rodeoId == null ? null : enRodeo(a, rodeoId);
                long d = 0;
                for (Tramo t : tramos(a)) {
                    if (!t.finca().equals(finca)) {
                        continue;
                    }
                    if (enRodeo == null) {
                        d += solape(t.desde(), t.hastaExcl(), mes, finMes);
                        continue;
                    }
                    for (Tramo r : enRodeo) {
                        LocalDate ini = max(t.desde(), r.desde());
                        LocalDate fin = min(t.hastaExcl(), r.hastaExcl());
                        if (ini.isBefore(fin)) {
                            d += solape(ini, fin, mes, finMes);
                        }
                    }
                }
                if (d > 0) {
                    dias.put(a.getId(), d);
                    total += d;
                }
            }
            if (total == 0) {
                porCategoria.values().forEach(v -> sinRepartir = sinRepartir.add(v));
                return;
            }
            BigDecimal totalDias = BigDecimal.valueOf(total);
            for (var e : dias.entrySet()) {
                BigDecimal fraccion = BigDecimal.valueOf(e.getValue()).divide(totalDias, 10, RoundingMode.HALF_UP);
                Map<CategoriaGasto, BigDecimal> suya =
                        parte.computeIfAbsent(e.getKey(), k -> new EnumMap<>(CategoriaGasto.class));
                porCategoria.forEach((cat, monto) -> suya.merge(cat, monto.multiply(fraccion), BigDecimal::add));
            }
        }

        EconomiaAnimal economia(Animal a, boolean conDesglose) {
            List<String> avisos = new ArrayList<>();
            CategoriaBovina cat = a.getEspecieId() == Especie.BOVINO
                    ? CategoriaBovina.de(a.getSexo(), a.getFechaNacimiento(), a.isDestetado(), a.getNumeroPartos(), hoy)
                    : null;

            BigDecimal inicial = a.getCostoInicialUsd();
            if (inicial == null && a.getOrigen() != Animal.Origen.NACIMIENTO) {
                avisos.add(a.getOrigen() == Animal.Origen.COMPRA
                        ? "Falta el precio de compra" : "Falta el valor de inventario");
            }
            BigDecimal san = sanidad.getOrDefault(a.getId(), BigDecimal.ZERO);
            Map<CategoriaGasto, BigDecimal> suya = parte.getOrDefault(a.getId(), Map.of());
            BigDecimal gastosFinca = suya.values().stream().reduce(BigDecimal.ZERO, BigDecimal::add);
            BigDecimal costo = nz(inicial).add(san).add(gastosFinca);

            int dias = (int) Math.max(0, ChronoUnit.DAYS.between(desde(a), hastaExcl(a)));
            BigDecimal costoDia = dias == 0 ? null
                    : san.add(gastosFinca).divide(BigDecimal.valueOf(dias), 2, RoundingMode.HALF_UP);

            BigDecimal precioKg = null;
            BigDecimal valor = null;
            OrigenValor origen;
            switch (a.getEstado()) {
                case VENDIDO -> {
                    valor = venta.get(a.getId());
                    origen = valor == null ? OrigenValor.SIN_DATOS : OrigenValor.VENTA;
                    if (valor == null) {
                        avisos.add("La venta no tiene precio");
                    }
                }
                case MUERTO -> {
                    valor = BigDecimal.ZERO;
                    origen = OrigenValor.MUERTE;
                }
                default -> {
                    precioKg = cat != null && precios.containsKey(cat.name()) ? precios.get(cat.name())
                            : precios.get(GENERAL);
                    if (a.getPesoActualKg() == null) {
                        avisos.add("Falta un pesaje");
                    }
                    if (precioKg == null) {
                        avisos.add("Falta el precio del kilo" + (cat == null ? "" : " para " + cat.etiqueta()));
                    }
                    if (a.getPesoActualKg() != null && precioKg != null) {
                        valor = a.getPesoActualKg().multiply(precioKg);
                        origen = OrigenValor.ESTIMADO;
                    } else {
                        origen = OrigenValor.SIN_DATOS;
                    }
                }
            }

            List<Rubro> rubros = !conDesglose ? List.of() : suya.entrySet().stream()
                    .sorted(Map.Entry.<CategoriaGasto, BigDecimal>comparingByValue().reversed())
                    .map(e -> new Rubro(e.getKey(), e.getKey().etiqueta(), usd(e.getValue())))
                    .toList();

            return new EconomiaAnimal(AnimalRef.de(a), cat == null ? null : cat.etiqueta(), a.getEstado(), dias,
                    inicial, usd(san), usd(gastosFinca), rubros, usd(costo), costoDia,
                    a.getPesoActualKg(), precioKg, origen, usd(valor),
                    valor == null ? null : usd(valor.subtract(costo)), avisos);
        }
    }

    private static Totales totales(List<EconomiaAnimal> filas) {
        BigDecimal costo = BigDecimal.ZERO;
        BigDecimal valor = BigDecimal.ZERO;
        BigDecimal ganancia = BigDecimal.ZERO;
        for (EconomiaAnimal e : filas) {
            costo = costo.add(e.costoTotalUsd());
            if (e.valorUsd() != null) {
                valor = valor.add(e.valorUsd());
                ganancia = ganancia.add(e.gananciaUsd());
            }
        }
        int incompletos = (int) filas.stream().filter(e -> !e.avisos().isEmpty()).count();
        return new Totales(filas.size(), usd(costo), usd(valor), usd(ganancia), incompletos);
    }

    static long solape(LocalDate a1, LocalDate a2, LocalDate b1, LocalDate b2) {
        LocalDate ini = a1.isAfter(b1) ? a1 : b1;
        LocalDate fin = a2.isBefore(b2) ? a2 : b2;
        return Math.max(0, ChronoUnit.DAYS.between(ini, fin));
    }

    private static LocalDate max(LocalDate a, LocalDate b) {
        return a.isAfter(b) ? a : b;
    }

    private static LocalDate min(LocalDate a, LocalDate b) {
        return a.isBefore(b) ? a : b;
    }

    private Animal buscar(UUID animalId) {
        return animales.findByIdAndClienteId(animalId, TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Animal no encontrado"));
    }

    private static LocalDate dia(Instant i) {
        return i.atZone(Periodo.ZONA).toLocalDate();
    }

    private static BigDecimal nz(BigDecimal b) {
        return b == null ? BigDecimal.ZERO : b;
    }

    private static BigDecimal usd(BigDecimal b) {
        return b == null ? null : b.setScale(2, RoundingMode.HALF_UP);
    }
}
