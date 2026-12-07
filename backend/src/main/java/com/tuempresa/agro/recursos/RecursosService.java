package com.tuempresa.agro.recursos;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Function;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.locationtech.jts.geom.Coordinate;
import org.locationtech.jts.geom.GeometryFactory;
import org.locationtech.jts.geom.Point;
import org.locationtech.jts.geom.Polygon;
import org.locationtech.jts.geom.PrecisionModel;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.establecimiento.EstablecimientoRepository;
import com.tuempresa.agro.produccion.Rodeo;
import com.tuempresa.agro.produccion.RodeoRepository;
import com.tuempresa.agro.recursos.RecursosDtos.EstadoFuenteRequest;
import com.tuempresa.agro.recursos.RecursosDtos.EstadoPotrero;
import com.tuempresa.agro.recursos.RecursosDtos.FuenteAguaDto;
import com.tuempresa.agro.recursos.RecursosDtos.FuenteAguaRequest;
import com.tuempresa.agro.recursos.RecursosDtos.HistorialFuente;
import com.tuempresa.agro.recursos.RecursosDtos.LoteUbicacion;
import com.tuempresa.agro.recursos.RecursosDtos.MovimientoRequest;
import com.tuempresa.agro.recursos.RecursosDtos.Ocupante;
import com.tuempresa.agro.recursos.RecursosDtos.PanelPastoreo;
import com.tuempresa.agro.recursos.RecursosDtos.PotreroDetalle;
import com.tuempresa.agro.recursos.RecursosDtos.PotreroEstado;
import com.tuempresa.agro.recursos.RecursosDtos.PotreroRequest;
import com.tuempresa.agro.recursos.RecursosDtos.RegistroDto;
import com.tuempresa.agro.recursos.RecursosDtos.RodeoUbicacion;
import com.tuempresa.agro.recursos.RecursosDtos.TramoEstadoAgua;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Potreros, fuentes de agua y pastoreo. El estado de cada potrero (ocupado,
 * en descanso, listo) se calcula al leer desde las estadías de los rodeos.
 */
@Service
public class RecursosService {

    static final ZoneId ZONA = ZoneId.of("America/Caracas");
    private static final GeometryFactory WGS84 = new GeometryFactory(new PrecisionModel(), 4326);
    private static final Duration TOLERANCIA_FUTURO = Duration.ofMinutes(10);
    /** Unidad animal: 450 kg de peso vivo. Los animales sin pesar cuentan como una UA. */
    private static final BigDecimal KG_UA = BigDecimal.valueOf(450);

    private final AccesoEstablecimiento acceso;
    private final EstablecimientoRepository establecimientos;
    private final PotreroRepository potreros;
    private final FuenteAguaRepository fuentes;
    private final RegistroPastoreoRepository registros;
    private final RodeoRepository rodeos;
    private final JdbcClient jdbc;
    private final EntityManager em;

    public RecursosService(AccesoEstablecimiento acceso, EstablecimientoRepository establecimientos,
                           PotreroRepository potreros, FuenteAguaRepository fuentes,
                           RegistroPastoreoRepository registros, RodeoRepository rodeos, JdbcClient jdbc,
                           EntityManager em) {
        this.acceso = acceso;
        this.establecimientos = establecimientos;
        this.potreros = potreros;
        this.fuentes = fuentes;
        this.registros = registros;
        this.rodeos = rodeos;
        this.jdbc = jdbc;
        this.em = em;
    }

    // ------------------------------------------------------------------ consultas

    @Transactional(readOnly = true)
    public PanelPastoreo panel(UUID establecimientoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        return armarPanel(u.clienteId(), establecimientoId);
    }

    @Transactional(readOnly = true)
    public PotreroDetalle detalle(UUID potreroId) {
        UsuarioActual u = UsuarioActual.requerido();
        Potrero p = potreros.findByIdAndClienteId(potreroId, u.clienteId()).orElseThrow(() -> noEncontrado("Potrero"));
        acceso.verificarLectura(p.getEstablecimientoId());
        Contexto ctx = contexto(u.clienteId(), p.getEstablecimientoId());
        LocalDate hoy = LocalDate.now(ZONA);
        Map<UUID, String> nombres = new HashMap<>();
        ctx.rodeos.values().forEach(rd -> nombres.put(rd.getId(), rd.getNombre()));
        List<RegistroPastoreo> historial = registros.findByClienteIdAndPotreroIdOrderByEntradaDesc(u.clienteId(), potreroId);
        // Lotes que pasaron por aquí, aunque ya estén cerrados o en otra finca.
        List<UUID> lotesIds = historial.stream().map(RegistroPastoreo::getLoteId).filter(Objects::nonNull).distinct().toList();
        if (!lotesIds.isEmpty()) {
            jdbc.sql("SELECT id, codigo FROM lote WHERE cliente_id = :cliente AND id IN (:ids)")
                    .param("cliente", u.clienteId()).param("ids", lotesIds)
                    .query((rs, i) -> nombres.put(rs.getObject("id", UUID.class), "Lote " + rs.getString("codigo")))
                    .list();
        }
        List<RegistroDto> dtos = historial.stream().map(r -> new RegistroDto(r.getId(), r.getRodeoId(), r.getLoteId(),
                nombres.getOrDefault(r.getGrupoId(), r.getLoteId() != null ? "Lote" : "Rodeo"), r.getEntrada(), r.getSalida(),
                dias(r.getEntrada(), r.getSalida() != null ? fecha(r.getSalida()) : hoy), r.getCabezas(),
                r.getObservacion(), r.isAnulado(), r.getMotivoAnulacion())).toList();
        List<FuenteAguaDto> agua = fuentes.findByClienteIdAndEstablecimientoIdOrderByNombre(u.clienteId(),
                p.getEstablecimientoId()).stream().filter(f -> potreroId.equals(f.getPotreroId()))
                .map(RecursosService::dto).toList();
        List<RegistroPastoreo> validos = historial.stream().filter(r -> !r.isAnulado()).toList();
        Map<UUID, List<String>> sup = superposiciones(
                potreros.findByClienteIdAndEstablecimientoIdOrderByNombre(u.clienteId(), p.getEstablecimientoId()));
        return new PotreroDetalle(estado(p, ctx, hoy, sup), dtos, agua, promedioOcupacion(validos), promedioDescanso(validos));
    }

    // ------------------------------------------------------------------ potreros

    @Transactional
    public PanelPastoreo crearPotrero(UUID establecimientoId, PotreroRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (r.id() != null && potreros.findByIdAndClienteId(r.id(), u.clienteId()).isPresent()) {
            return armarPanel(u.clienteId(), establecimientoId); // reintento
        }
        Potrero p = new Potrero(r.id() != null ? r.id() : UUID.randomUUID(), u.clienteId(), establecimientoId);
        aplicar(p, r);
        em.persist(p);
        return armarPanel(u.clienteId(), establecimientoId);
    }

    @Transactional
    public PanelPastoreo editarPotrero(UUID potreroId, PotreroRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        Potrero p = potreros.findByIdAndClienteId(potreroId, u.clienteId()).orElseThrow(() -> noEncontrado("Potrero"));
        acceso.verificarEscritura(p.getEstablecimientoId());
        aplicar(p, r);
        if (r.activo() != null && r.activo() != p.isActivo()) {
            if (!r.activo() && registros.abiertos(u.clienteId(), p.getEstablecimientoId()).stream()
                    .anyMatch(x -> x.getPotreroId().equals(p.getId()))) {
                throw conflicto("No se puede dar de baja un potrero con animales: mueve primero los rodeos");
            }
            p.setActivo(r.activo());
        }
        return armarPanel(u.clienteId(), p.getEstablecimientoId());
    }

    private void aplicar(Potrero p, PotreroRequest r) {
        String nombre = r.nombre().trim();
        if (potreros.existeNombre(p.getEstablecimientoId(), nombre, p.getId())) {
            throw conflicto("Ya existe el potrero " + nombre + " en esta finca");
        }
        Polygon poligono = r.vertices() == null ? null : poligono(r.vertices());
        BigDecimal superficie = poligono != null ? superficie(poligono)
                : r.superficieHa() != null ? r.superficieHa().setScale(2, RoundingMode.HALF_UP) : null;
        short descanso = r.descansoObjetivoDias() != null ? r.descansoObjetivoDias().shortValue()
                : p.getDescansoObjetivoDias();
        p.actualizar(nombre, poligono, superficie, vacioANull(r.pasto()), descanso, vacioANull(r.observacion()));
    }

    /** [lat, lng] → polígono WGS84 válido (anillo cerrado, sin bordes cruzados). */
    static Polygon poligono(List<List<Double>> vertices) {
        LinkedHashSet<Coordinate> puntos = new LinkedHashSet<>();
        for (List<Double> v : vertices) {
            double lat = v.get(0);
            double lng = v.get(1);
            if (Math.abs(lat) > 90 || Math.abs(lng) > 180) {
                throw invalido("Coordenada fuera de rango: " + lat + ", " + lng);
            }
            puntos.add(new Coordinate(lng, lat));
        }
        if (puntos.size() < 3) {
            throw invalido("El potrero necesita al menos 3 puntos distintos");
        }
        List<Coordinate> anillo = new ArrayList<>(puntos);
        anillo.add(anillo.getFirst());
        Polygon p = WGS84.createPolygon(anillo.toArray(Coordinate[]::new));
        if (!p.isValid() || p.getArea() == 0) {
            throw invalido("Los bordes del potrero se cruzan: marca los puntos en orden, siguiendo la cerca");
        }
        return p;
    }

    /** Hectáreas sobre el elipsoide (PostGIS geography), no en grados. */
    private BigDecimal superficie(Polygon p) {
        BigDecimal ha = jdbc.sql("SELECT round((ST_Area(ST_GeomFromText(:wkt, 4326)::geography) / 10000)::numeric, 2)")
                .param("wkt", p.toText()).query(BigDecimal.class).single();
        if (ha.signum() <= 0) {
            throw invalido("El potrero es demasiado chico (menos de 0,01 ha)");
        }
        return ha;
    }

    // ------------------------------------------------------------------ agua

    @Transactional
    public PanelPastoreo crearFuente(UUID establecimientoId, FuenteAguaRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (r.id() != null && fuentes.findByIdAndClienteId(r.id(), u.clienteId()).isPresent()) {
            return armarPanel(u.clienteId(), establecimientoId);
        }
        if ((r.latitud() == null) != (r.longitud() == null)) {
            throw invalido("Latitud y longitud van juntas");
        }
        String nombre = r.nombre().trim();
        if (fuentes.existeNombre(establecimientoId, nombre)) {
            throw conflicto("Ya existe la fuente de agua " + nombre);
        }
        if (r.potreroId() != null) {
            potreros.findByIdAndClienteId(r.potreroId(), u.clienteId())
                    .filter(p -> p.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> invalido("El potrero no es de esta finca"));
        }
        Point punto = r.latitud() == null ? null : WGS84.createPoint(new Coordinate(r.longitud(), r.latitud()));
        FuenteAgua f = new FuenteAgua(r.id() != null ? r.id() : UUID.randomUUID(), u.clienteId(), establecimientoId,
                r.potreroId(), nombre, r.tipo(), punto, r.capacidadLitros(), vacioANull(r.observacion()));
        em.persist(f);
        em.flush(); // la FK del historial necesita la fuente
        registrarCambio(f, null, u.id());
        return armarPanel(u.clienteId(), establecimientoId);
    }

    @Transactional
    public PanelPastoreo cambiarEstadoFuente(UUID fuenteId, EstadoFuenteRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        FuenteAgua f = fuentes.findByIdAndClienteId(fuenteId, u.clienteId()).orElseThrow(() -> noEncontrado("Fuente de agua"));
        acceso.verificarEscritura(f.getEstablecimientoId());
        Instant desde = r.fecha() != null ? r.fecha() : Instant.now();
        if (r.estado() != f.getEstado()) {
            if (desde.isAfter(Instant.now().plus(TOLERANCIA_FUTURO))) {
                throw invalido("La fecha no puede ser futura");
            }
            if (desde.isBefore(f.getEstadoDesde())) {
                throw conflicto("La fuente está " + f.getEstado().name().toLowerCase() + " desde el "
                        + fecha(f.getEstadoDesde()) + ": el cambio tiene que ser posterior");
            }
        }
        String nota = vacioANull(r.observacion());
        if (f.cambiarEstado(r.estado(), desde, nota)) {
            registrarCambio(f, nota, u.id());
        }
        return armarPanel(u.clienteId(), f.getEstablecimientoId());
    }

    private void registrarCambio(FuenteAgua f, String observacion, UUID usuario) {
        jdbc.sql("""
                INSERT INTO cambio_estado_agua (cliente_id, fuente_id, estado, desde, observacion, usuario_id)
                VALUES (:cliente, :fuente, :estado, :desde, :obs, :usuario)""")
                .param("cliente", f.getClienteId()).param("fuente", f.getId()).param("estado", f.getEstado().name())
                .param("desde", java.sql.Timestamp.from(f.getEstadoDesde())).param("obs", observacion)
                .param("usuario", usuario)
                .update();
    }

    /** Cambios de estado de una fuente y los días del último año en cada estado. */
    @Transactional(readOnly = true)
    public HistorialFuente historialFuente(UUID fuenteId) {
        UsuarioActual u = UsuarioActual.requerido();
        FuenteAgua f = fuentes.findByIdAndClienteId(fuenteId, u.clienteId()).orElseThrow(() -> noEncontrado("Fuente de agua"));
        acceso.verificarLectura(f.getEstablecimientoId());
        record Cambio(FuenteAgua.Estado estado, Instant desde, String observacion) {
        }
        List<Cambio> cambios = jdbc.sql("""
                SELECT estado, desde, observacion FROM cambio_estado_agua
                WHERE cliente_id = :cliente AND fuente_id = :fuente
                ORDER BY desde, registrado_en""")
                .param("cliente", u.clienteId()).param("fuente", fuenteId)
                .query((rs, i) -> new Cambio(FuenteAgua.Estado.valueOf(rs.getString("estado")),
                        rs.getTimestamp("desde").toInstant(), rs.getString("observacion")))
                .list();
        LocalDate hoy = LocalDate.now(ZONA);
        LocalDate haceUnAnio = hoy.minusDays(365);
        Map<FuenteAgua.Estado, Integer> dias = new java.util.EnumMap<>(FuenteAgua.Estado.class);
        List<TramoEstadoAgua> tramos = new ArrayList<>();
        for (int i = 0; i < cambios.size(); i++) {
            Cambio c = cambios.get(i);
            Instant hasta = i + 1 < cambios.size() ? cambios.get(i + 1).desde() : null;
            LocalDate fin = hasta == null ? hoy : fecha(hasta);
            tramos.add(new TramoEstadoAgua(c.estado(), c.desde(), hasta, dias(c.desde(), fin), c.observacion()));
            LocalDate inicio = fecha(c.desde()).isBefore(haceUnAnio) ? haceUnAnio : fecha(c.desde());
            long enElAnio = ChronoUnit.DAYS.between(inicio, fin);
            if (enElAnio > 0) {
                dias.merge(c.estado(), (int) enElAnio, Integer::sum);
            }
        }
        java.util.Collections.reverse(tramos);
        return new HistorialFuente(dto(f), tramos, dias);
    }

    // ------------------------------------------------------------------ pastoreo

    /**
     * Mueve un rodeo a un potrero (o lo saca, sin destino). Cierra la estadía
     * anterior con la misma fecha. Idempotente por id.
     */
    @Transactional
    public PanelPastoreo mover(UUID establecimientoId, MovimientoRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        UUID cliente = u.clienteId();
        if (registros.findByIdAndClienteId(r.id(), cliente).isPresent()) {
            return armarPanel(cliente, establecimientoId);
        }
        if ((r.rodeoId() == null) == (r.loteId() == null)) {
            throw invalido("Indica el rodeo o el lote que se mueve (uno de los dos)");
        }
        UUID grupo;
        String nombre;
        if (r.rodeoId() != null) {
            Rodeo rodeo = rodeos.findByIdAndClienteId(r.rodeoId(), cliente)
                    .filter(x -> x.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> noEncontrado("Rodeo"));
            grupo = rodeo.getId();
            nombre = "El rodeo " + rodeo.getNombre();
        } else {
            LoteInfo lote = jdbc.sql("""
                    SELECT id, codigo, estado, establecimiento_id FROM lote WHERE id = :id AND cliente_id = :cliente""")
                    .param("id", r.loteId()).param("cliente", cliente)
                    .query((rs, i) -> rs.getObject("establecimiento_id", UUID.class).equals(establecimientoId)
                            ? new LoteInfo(rs.getString("codigo"), rs.getString("estado")) : null)
                    .optional().orElseThrow(() -> noEncontrado("Lote"));
            if (!"ACTIVO".equals(lote.estado())) {
                throw conflicto("El lote " + lote.codigo() + " está cerrado");
            }
            grupo = r.loteId();
            nombre = "El lote " + lote.codigo();
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        if (fecha.isAfter(Instant.now().plus(TOLERANCIA_FUTURO))) {
            throw invalido("La fecha no puede ser futura");
        }
        Potrero destino = null;
        if (r.potreroId() != null) {
            destino = potreros.findByIdAndClienteId(r.potreroId(), cliente)
                    .filter(p -> p.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> noEncontrado("Potrero"));
            if (!destino.isActivo()) {
                throw conflicto("El potrero " + destino.getNombre() + " está dado de baja");
            }
        }
        Instant ultimo = registros.ultimoMovimiento(cliente, grupo);
        if (ultimo != null && fecha.isBefore(ultimo)) {
            throw conflicto(nombre + " ya tiene un movimiento posterior (" + fecha(ultimo) + "); anúlalo primero");
        }
        // Un lote trasladado puede haber dejado abierta su estadía en la finca de origen: se cierra aquí.
        Optional<RegistroPastoreo> abierto = registros.abiertoDelGrupo(cliente, grupo);
        if (abierto.isPresent()) {
            if (destino != null && abierto.get().getPotreroId().equals(destino.getId())) {
                throw conflicto(nombre + " ya está en " + destino.getNombre());
            }
            abierto.get().cerrar(fecha);
            em.flush(); // antes del INSERT: una sola estadía abierta por rodeo o lote (índice único)
        }
        if (destino != null) {
            Map<UUID, Carga> cargas = contarAnimales(cliente, establecimientoId);
            cargas.putAll(contarLotes(cliente, establecimientoId).cargas());
            int cabezas = cargas.getOrDefault(grupo, Carga.VACIA).cabezas;
            em.persist(new RegistroPastoreo(r.id(), cliente, establecimientoId, destino.getId(), r.rodeoId(),
                    r.loteId(), fecha, cabezas, vacioANull(r.observacion()), u.id()));
        }
        return armarPanel(cliente, establecimientoId);
    }

    /**
     * Anula la estadía actual de un rodeo (cargada por error). Si el rodeo venía
     * de otro potrero, vuelve a quedar allí.
     */
    @Transactional
    public PanelPastoreo anular(UUID registroId, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        RegistroPastoreo reg = registros.findByIdAndClienteId(registroId, u.clienteId())
                .orElseThrow(() -> noEncontrado("Registro de pastoreo"));
        acceso.verificarEscritura(reg.getEstablecimientoId());
        if (!reg.isAnulado()) {
            if (reg.getSalida() != null) {
                throw conflicto("Solo se puede anular la estadía actual del rodeo");
            }
            reg.anular(vacioANull(motivo));
            em.flush(); // antes de reabrir la anterior (índice único de estadía abierta)
            registros.cerradosEn(u.clienteId(), reg.getGrupoId(), reg.getEntrada()).forEach(RegistroPastoreo::reabrir);
        }
        return armarPanel(u.clienteId(), reg.getEstablecimientoId());
    }

    // ------------------------------------------------------------------ armado

    /** Datos compartidos para calcular el estado de los potreros de una finca. */
    private record Contexto(Map<UUID, Rodeo> rodeos, Map<UUID, LoteActivo> lotes, Map<UUID, Carga> cargas,
                            List<RegistroPastoreo> abiertos, Map<UUID, Instant> ultimaSalida) {

        /** Nombre para mostrar del rodeo o lote de una estadía. */
        String nombre(RegistroPastoreo r) {
            if (r.getLoteId() != null) {
                LoteActivo l = lotes.get(r.getLoteId());
                return l == null ? "Lote" : "Lote " + l.codigo();
            }
            Rodeo rd = rodeos.get(r.getRodeoId());
            return rd == null ? "Rodeo" : rd.getNombre();
        }
    }

    private record Carga(int cabezas, BigDecimal ua) {
        static final Carga VACIA = new Carga(0, BigDecimal.ZERO);
    }

    private record LoteInfo(String codigo, String estado) {
    }

    private record LoteActivo(UUID id, String codigo, String especie) {
    }

    private record Lotes(Map<UUID, LoteActivo> lotes, Map<UUID, Carga> cargas) {
    }

    private Contexto contexto(UUID cliente, UUID est) {
        Map<UUID, Rodeo> rds = rodeos.findByClienteIdAndEstablecimientoIdOrderByNombre(cliente, est).stream()
                .collect(Collectors.toMap(Rodeo::getId, Function.identity(), (a, b) -> a, java.util.LinkedHashMap::new));
        Map<UUID, Instant> salidas = new HashMap<>();
        for (Object[] fila : registros.ultimasSalidas(cliente, est)) {
            salidas.put((UUID) fila[0], (Instant) fila[1]);
        }
        Lotes lts = contarLotes(cliente, est);
        Map<UUID, Carga> cargas = contarAnimales(cliente, est);
        cargas.putAll(lts.cargas());
        // La estadía de un lote que se cerró o se trasladó a otra finca no ocupa el potrero
        // (queda abierta en la base: si se anula el traslado, el lote vuelve a estar ahí).
        List<RegistroPastoreo> abiertos = registros.abiertos(cliente, est).stream()
                .filter(r -> r.getLoteId() == null || lts.lotes().containsKey(r.getLoteId())).toList();
        return new Contexto(rds, lts.lotes(), cargas, abiertos, salidas);
    }

    /**
     * Lotes activos de la finca con su carga: actuales × peso promedio, o un peso
     * típico por especie si nunca se pesaron (cerdo 60 kg, gallina 2, pato 3).
     */
    private Lotes contarLotes(UUID cliente, UUID est) {
        Map<UUID, LoteActivo> lts = new java.util.LinkedHashMap<>();
        Map<UUID, Carga> cargas = new HashMap<>();
        jdbc.sql("""
                SELECT l.id, l.codigo, e.nombre AS especie, l.cantidad_actual,
                       l.cantidad_actual * coalesce(l.peso_promedio_kg,
                           CASE l.especie_id WHEN 2 THEN 60 WHEN 5 THEN 2 WHEN 6 THEN 2 ELSE 3 END) AS kg
                FROM lote l JOIN especie e ON e.id = l.especie_id
                WHERE l.cliente_id = :cliente AND l.establecimiento_id = :est AND l.estado = 'ACTIVO'""")
                .param("cliente", cliente).param("est", est)
                .query((rs, i) -> {
                    UUID id = rs.getObject("id", UUID.class);
                    lts.put(id, new LoteActivo(id, rs.getString("codigo"), rs.getString("especie")));
                    return cargas.put(id, new Carga(rs.getInt("cantidad_actual"),
                            rs.getBigDecimal("kg").divide(KG_UA, 1, RoundingMode.HALF_UP)));
                })
                .list();
        return new Lotes(lts, cargas);
    }

    private Map<UUID, Carga> contarAnimales(UUID cliente, UUID est) {
        Map<UUID, Carga> m = new HashMap<>();
        jdbc.sql("""
                SELECT rodeo_id, count(*) AS cabezas, sum(coalesce(peso_actual_kg, :kgUa)) AS kg
                FROM animal
                WHERE cliente_id = :cliente AND establecimiento_id = :est AND estado = 'ACTIVO' AND rodeo_id IS NOT NULL
                GROUP BY rodeo_id""")
                .param("kgUa", KG_UA).param("cliente", cliente).param("est", est)
                .query((rs, i) -> m.put(rs.getObject("rodeo_id", UUID.class), new Carga(rs.getInt("cabezas"),
                        rs.getBigDecimal("kg").divide(KG_UA, 1, RoundingMode.HALF_UP))))
                .list();
        return m;
    }

    private PanelPastoreo armarPanel(UUID cliente, UUID est) {
        Contexto ctx = contexto(cliente, est);
        LocalDate hoy = LocalDate.now(ZONA);
        List<Potrero> todos = potreros.findByClienteIdAndEstablecimientoIdOrderByNombre(cliente, est);
        Map<UUID, List<String>> sup = superposiciones(todos);
        List<PotreroEstado> lista = todos.stream()
                .sorted(Comparator.comparing(Potrero::getNombre, RecursosService::compararNatural))
                .map(p -> estado(p, ctx, hoy, sup)).toList();
        List<PotreroEstado> activos = lista.stream().filter(PotreroEstado::activo).toList();

        Map<UUID, RegistroPastoreo> dondeEsta = ctx.abiertos.stream()
                .collect(Collectors.toMap(RegistroPastoreo::getGrupoId, Function.identity()));
        List<RodeoUbicacion> ubicaciones = ctx.rodeos.values().stream().filter(Rodeo::isActivo).map(rd -> {
            Carga c = ctx.cargas.getOrDefault(rd.getId(), Carga.VACIA);
            RegistroPastoreo reg = dondeEsta.get(rd.getId());
            return new RodeoUbicacion(rd.getId(), rd.getNombre(), c.cabezas, c.ua,
                    reg == null ? null : reg.getPotreroId(), reg == null ? null : reg.getId(),
                    reg == null ? null : reg.getEntrada());
        }).toList();
        List<LoteUbicacion> lotes = ctx.lotes.values().stream()
                .sorted(Comparator.comparing(LoteActivo::codigo, RecursosService::compararNatural)).map(l -> {
                    Carga c = ctx.cargas.getOrDefault(l.id(), Carga.VACIA);
                    RegistroPastoreo reg = dondeEsta.get(l.id());
                    return new LoteUbicacion(l.id(), l.codigo(), l.especie(), c.cabezas, c.ua,
                            reg == null ? null : reg.getPotreroId(), reg == null ? null : reg.getId(),
                            reg == null ? null : reg.getEntrada());
                }).toList();

        List<FuenteAguaDto> agua = fuentes.findByClienteIdAndEstablecimientoIdOrderByNombre(cliente, est).stream()
                .map(RecursosService::dto).toList();

        // Centro del mapa: la ubicación de la finca o, si no tiene, el promedio de los potreros.
        Double lat = null;
        Double lng = null;
        Point ubic = establecimientos.findById(est).map(e -> e.getUbicacion()).orElse(null);
        if (ubic != null) {
            lat = ubic.getY();
            lng = ubic.getX();
        } else {
            List<PotreroEstado> conMapa = activos.stream().filter(p -> p.centroLat() != null).toList();
            if (!conMapa.isEmpty()) {
                lat = conMapa.stream().mapToDouble(PotreroEstado::centroLat).average().orElseThrow();
                lng = conMapa.stream().mapToDouble(PotreroEstado::centroLng).average().orElseThrow();
            }
        }
        BigDecimal total = activos.stream().map(PotreroEstado::superficieHa).filter(Objects::nonNull)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        return new PanelPastoreo(lat, lng, total,
                (int) activos.stream().filter(p -> p.estado() == EstadoPotrero.OCUPADO).count(),
                (int) activos.stream().filter(p -> p.estado() == EstadoPotrero.LISTO
                        || p.estado() == EstadoPotrero.SIN_USO).count(),
                (int) activos.stream().filter(p -> p.estado() == EstadoPotrero.DESCANSO).count(),
                lista, ubicaciones, lotes, agua);
    }

    /**
     * Potreros activos cuyos dibujos se pisan más del 2 % del más chico. Las
     * cercas compartidas solo se tocan (área 0) y un error chico al marcar las
     * esquinas no avisa. Se calcula en grados: para comparar proporciones dentro
     * de una finca alcanza.
     */
    static Map<UUID, List<String>> superposiciones(List<Potrero> lista) {
        List<Potrero> conMapa = lista.stream().filter(p -> p.isActivo() && p.getPoligono() != null)
                .sorted(Comparator.comparing(Potrero::getNombre, RecursosService::compararNatural)).toList();
        Map<UUID, List<String>> m = new HashMap<>();
        for (int i = 0; i < conMapa.size(); i++) {
            Polygon a = conMapa.get(i).getPoligono();
            for (int j = i + 1; j < conMapa.size(); j++) {
                Polygon b = conMapa.get(j).getPoligono();
                if (!a.getEnvelopeInternal().intersects(b.getEnvelopeInternal())) {
                    continue;
                }
                double comun = a.intersection(b).getArea();
                if (comun > 0.02 * Math.min(a.getArea(), b.getArea())) {
                    m.computeIfAbsent(conMapa.get(i).getId(), k -> new ArrayList<>()).add(conMapa.get(j).getNombre());
                    m.computeIfAbsent(conMapa.get(j).getId(), k -> new ArrayList<>()).add(conMapa.get(i).getNombre());
                }
            }
        }
        return m;
    }

    private static PotreroEstado estado(Potrero p, Contexto ctx, LocalDate hoy, Map<UUID, List<String>> sup) {
        List<RegistroPastoreo> aqui = ctx.abiertos.stream().filter(r -> r.getPotreroId().equals(p.getId()))
                .sorted(Comparator.comparing(RegistroPastoreo::getEntrada)).toList();
        List<Ocupante> ocupantes = aqui.stream().map(r -> {
            Carga c = ctx.cargas.getOrDefault(r.getGrupoId(), Carga.VACIA);
            return new Ocupante(r.getId(), r.getRodeoId(), r.getLoteId(), ctx.nombre(r), r.getEntrada(),
                    c.cabezas, c.ua);
        }).toList();

        EstadoPotrero estado;
        Integer diasOcupacion = null;
        Integer diasDescanso = null;
        LocalDate listoEl = null;
        Instant salida = ctx.ultimaSalida.get(p.getId());
        if (!p.isActivo()) {
            estado = EstadoPotrero.BAJA;
        } else if (!aqui.isEmpty()) {
            estado = EstadoPotrero.OCUPADO;
            diasOcupacion = dias(aqui.getFirst().getEntrada(), hoy);
        } else if (salida != null) {
            diasDescanso = dias(salida, hoy);
            listoEl = fecha(salida).plusDays(p.getDescansoObjetivoDias());
            estado = diasDescanso >= p.getDescansoObjetivoDias() ? EstadoPotrero.LISTO : EstadoPotrero.DESCANSO;
        } else {
            estado = EstadoPotrero.SIN_USO;
        }

        BigDecimal carga = null;
        if (!ocupantes.isEmpty() && p.getSuperficieHa() != null) {
            BigDecimal ua = ocupantes.stream().map(Ocupante::ua).reduce(BigDecimal.ZERO, BigDecimal::add);
            carga = ua.divide(p.getSuperficieHa(), 2, RoundingMode.HALF_UP);
        }

        List<List<Double>> vertices = null;
        Double cLat = null;
        Double cLng = null;
        if (p.getPoligono() != null) {
            Coordinate[] cs = p.getPoligono().getExteriorRing().getCoordinates();
            vertices = new ArrayList<>(cs.length - 1);
            for (int i = 0; i < cs.length - 1; i++) { // sin repetir el primero
                vertices.add(List.of(cs[i].y, cs[i].x));
            }
            Point c = p.getPoligono().getInteriorPoint(); // siempre dentro, aunque tenga forma de L
            cLat = c.getY();
            cLng = c.getX();
        }
        return new PotreroEstado(p.getId(), p.getNombre(), vertices, cLat, cLng, p.getSuperficieHa(), p.getPasto(),
                p.getDescansoObjetivoDias(), p.isActivo(), p.getObservacion(), estado, diasOcupacion, diasDescanso,
                listoEl, carga, ocupantes, sup.getOrDefault(p.getId(), List.of()));
    }

    // ------------------------------------------------------------------ promedios

    private static Integer promedioOcupacion(List<RegistroPastoreo> regs) {
        var dias = regs.stream().filter(r -> r.getSalida() != null)
                .mapToLong(r -> ChronoUnit.DAYS.between(fecha(r.getEntrada()), fecha(r.getSalida()))).toArray();
        return dias.length == 0 ? null : (int) Math.round(java.util.Arrays.stream(dias).average().orElseThrow());
    }

    /** Descansos = huecos entre estadías (unidas si se superponen varios rodeos). */
    private static Integer promedioDescanso(List<RegistroPastoreo> regs) {
        List<RegistroPastoreo> orden = regs.stream().sorted(Comparator.comparing(RegistroPastoreo::getEntrada)).toList();
        List<Long> huecos = new ArrayList<>();
        Instant finTramo = null;
        boolean abierto = false;
        for (RegistroPastoreo r : orden) {
            if (finTramo != null && !abierto && r.getEntrada().isAfter(finTramo)) {
                huecos.add(ChronoUnit.DAYS.between(fecha(finTramo), fecha(r.getEntrada())));
            }
            if (r.getSalida() == null) {
                abierto = true;
            } else if (finTramo == null || r.getSalida().isAfter(finTramo)) {
                finTramo = r.getSalida();
            }
        }
        return huecos.isEmpty() ? null
                : (int) Math.round(huecos.stream().mapToLong(Long::longValue).average().orElseThrow());
    }

    // ------------------------------------------------------------------ utilidades

    private static FuenteAguaDto dto(FuenteAgua f) {
        Point p = f.getUbicacion();
        return new FuenteAguaDto(f.getId(), f.getNombre(), f.getTipo(), f.getPotreroId(),
                p == null ? null : p.getY(), p == null ? null : p.getX(), f.getCapacidadLitros(), f.getEstado(),
                f.getEstadoDesde(), f.getObservacion());
    }

    private static LocalDate fecha(Instant i) {
        return LocalDate.ofInstant(i, ZONA);
    }

    private static int dias(Instant desde, LocalDate hasta) {
        return (int) Math.max(0, ChronoUnit.DAYS.between(fecha(desde), hasta));
    }

    private static final Pattern NUMERO = Pattern.compile("\\d+|\\D+");

    /** "Potrero 2" antes que "Potrero 10". */
    public static int compararNatural(String a, String b) {
        Matcher ma = NUMERO.matcher(a.toLowerCase());
        Matcher mb = NUMERO.matcher(b.toLowerCase());
        while (ma.find() && mb.find()) {
            String x = ma.group();
            String y = mb.group();
            int c = Character.isDigit(x.charAt(0)) && Character.isDigit(y.charAt(0))
                    ? new java.math.BigInteger(x).compareTo(new java.math.BigInteger(y))
                    : x.compareTo(y);
            if (c != 0) {
                return c;
            }
        }
        return Integer.compare(a.length(), b.length());
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    private static ResponseStatusException conflicto(String mensaje) {
        return new ResponseStatusException(HttpStatus.CONFLICT, mensaje);
    }

    private static ResponseStatusException noEncontrado(String que) {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, que + " no encontrado");
    }
}
