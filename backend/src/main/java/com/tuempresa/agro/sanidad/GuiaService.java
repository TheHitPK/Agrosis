package com.tuempresa.agro.sanidad;

import java.time.LocalDate;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.archivos.Archivo;
import com.tuempresa.agro.archivos.ArchivoService;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.Animal;
import com.tuempresa.agro.produccion.AnimalRepository;
import com.tuempresa.agro.produccion.Lote;
import com.tuempresa.agro.produccion.LoteRepository;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;
import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.sanidad.GuiasDtos.AnimalGuia;
import com.tuempresa.agro.sanidad.GuiasDtos.Certificado;
import com.tuempresa.agro.sanidad.GuiasDtos.Estado;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaDetalle;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaRequest;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaResumen;
import com.tuempresa.agro.sanidad.GuiasDtos.LoteGuia;
import com.tuempresa.agro.sanidad.GuiasDtos.LoteItem;
import com.tuempresa.agro.tenant.Rif;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Guías de movilización (SIGMAV). La guía se tramita en el sistema del INSAI
 * y aquí se registra con su número; no hay integración directa todavía (cuando
 * el INSAI ofrezca una API, el puerto {@code IntegracionInsai} va en {@link #crear}).
 *
 * <p>La venta se enlaza desde el evento VENTA ({@code datos.guiaId}); la valida
 * {@code produccion.GuiasDeVenta}. Lo vendido con cada guía y su estado se
 * calculan al leer.
 */
@Service
public class GuiaService {

    private final GuiaMovilizacionRepository guias;
    private final GuiaMovilizacionItemRepository items;
    private final AnimalRepository animales;
    private final LoteRepository lotes;
    private final AccesoEstablecimiento acceso;
    private final ArchivoService archivos;
    private final JdbcClient jdbc;
    private final EntityManager em;

    public GuiaService(GuiaMovilizacionRepository guias, GuiaMovilizacionItemRepository items,
                       AnimalRepository animales, LoteRepository lotes, AccesoEstablecimiento acceso,
                       ArchivoService archivos, JdbcClient jdbc, EntityManager em) {
        this.guias = guias;
        this.items = items;
        this.animales = animales;
        this.lotes = lotes;
        this.acceso = acceso;
        this.archivos = archivos;
        this.jdbc = jdbc;
        this.em = em;
    }

    // ------------------------------------------------------------------ consultas

    /**
     * Guías de la finca, las más recientes primero. Con {@code animalId} o
     * {@code loteId}, solo las que amparan a ese animal o lote (para elegir la
     * guía al registrar la venta).
     */
    @Transactional(readOnly = true)
    public List<GuiaResumen> listar(UUID establecimientoId, boolean incluirAnuladas, UUID animalId, UUID loteId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        List<GuiaMovilizacion> lista = guias
                .findByClienteIdAndEstablecimientoIdOrderByEmitidaDescCreadoEnDesc(u.clienteId(), establecimientoId)
                .stream().filter(g -> incluirAnuladas || !g.isAnulada()).toList();
        Map<UUID, List<GuiaMovilizacionItem>> porGuia = itemsPorGuia(u.clienteId(), lista);
        if (animalId != null || loteId != null) {
            lista = lista.stream().filter(g -> porGuia.getOrDefault(g.getId(), List.of()).stream()
                    .anyMatch(i -> (animalId != null && animalId.equals(i.getAnimalId()))
                            || (loteId != null && loteId.equals(i.getLoteId())))).toList();
        }
        Ventas ventas = ventas(u.clienteId(), lista.stream().map(GuiaMovilizacion::getId).toList());
        LocalDate hoy = LocalDate.now(Periodo.ZONA);
        return lista.stream().map(g -> {
            Conteo c = contar(g, porGuia.getOrDefault(g.getId(), List.of()), ventas);
            return new GuiaResumen(g.getId(), g.getEstablecimientoId(), g.getNumero(), g.getMotivo(), g.getEmitida(),
                    g.getVence(), g.getDestino(), estado(g, c, hoy), c.cabezas(), c.vendidos(), g.getDocumentoId());
        }).toList();
    }

    @Transactional(readOnly = true)
    public GuiaDetalle detalle(UUID guiaId) {
        GuiaMovilizacion g = buscar(guiaId);
        acceso.verificarLectura(g.getEstablecimientoId());
        return armarDetalle(g);
    }

    // ------------------------------------------------------------------ alta

    @Transactional
    public GuiaDetalle crear(UUID establecimientoId, GuiaRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        var previa = guias.findByIdAndClienteId(r.id(), u.clienteId());
        if (previa.isPresent()) {
            if (!previa.get().getEstablecimientoId().equals(establecimientoId)) {
                throw conflicto("Ese id de guía ya existe en otra finca");
            }
            return armarDetalle(previa.get()); // reintento de un alta hecha sin señal
        }

        String numero = r.numero().trim().toUpperCase();
        if (r.vence().isBefore(r.emitida())) {
            throw invalido("La guía no puede vencer antes de emitirse");
        }
        if (r.emitida().isAfter(LocalDate.now(Periodo.ZONA))) {
            throw invalido("La fecha de emisión no puede ser futura");
        }
        if (guias.existeNumero(u.clienteId(), numero)) {
            throw conflicto("Ya está registrada la guía " + numero);
        }
        List<UUID> animalIds = r.animalIds() == null ? List.of() : List.copyOf(new LinkedHashSet<>(r.animalIds()));
        List<LoteItem> loteItems = r.lotes() == null ? List.of() : r.lotes();
        if (animalIds.isEmpty() && loteItems.isEmpty()) {
            throw invalido("Indica los animales o lotes que ampara la guía");
        }

        List<Animal> lista = animalIds.isEmpty() ? List.of() : animales.findByClienteIdAndIdIn(u.clienteId(), animalIds);
        if (lista.size() != animalIds.size()
                || lista.stream().anyMatch(a -> !a.getEstablecimientoId().equals(establecimientoId))) {
            throw invalido("Hay animales que no pertenecen a esta finca");
        }
        lista.stream().filter(a -> a.getEstado() != Animal.Estado.ACTIVO).findFirst().ifPresent(a -> {
            throw invalido("El animal " + a.getIdentificacion() + " ya fue dado de baja");
        });
        Set<UUID> vistos = new HashSet<>();
        for (LoteItem li : loteItems) {
            if (!vistos.add(li.loteId())) {
                throw invalido("Un lote aparece dos veces en la guía");
            }
            Lote l = lotes.findByIdAndClienteId(li.loteId(), u.clienteId())
                    .filter(x -> x.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> invalido("Hay lotes que no pertenecen a esta finca"));
            if (l.getEstado() != Lote.Estado.ACTIVO) {
                throw invalido("El lote " + l.getCodigo() + " está cerrado");
            }
            if (li.cantidad() > l.getCantidadActual()) {
                throw invalido("El lote " + l.getCodigo() + " tiene " + l.getCantidadActual() + " animales");
            }
        }

        List<Map<String, Object>> certificados = r.certificados() == null ? List.of() : r.certificados().stream()
                .map(c -> {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("tipo", c.tipo().name());
                    if (c.numero() != null && !c.numero().isBlank()) {
                        m.put("numero", c.numero().trim());
                    }
                    if (c.fecha() != null) {
                        m.put("fecha", c.fecha().toString());
                    }
                    return m;
                }).toList();

        GuiaMovilizacion g = new GuiaMovilizacion(r.id(), u.clienteId(), establecimientoId, numero, r.motivo(),
                r.emitida(), r.vence(), r.destino().trim(), Rif.normalizar(r.destinoRif()), vacio(r.destinoUbicacion()),
                vacio(r.transportista()), r.placa() == null || r.placa().isBlank() ? null : r.placa().trim().toUpperCase(),
                certificados, vacio(r.observacion()), u.id());
        em.persist(g);
        em.flush(); // las líneas (IDENTITY) se insertan al instante y apuntan a la guía
        for (UUID animalId : animalIds) {
            em.persist(new GuiaMovilizacionItem(u.clienteId(), g.getId(), animalId, null, 1));
        }
        for (LoteItem li : loteItems) {
            em.persist(new GuiaMovilizacionItem(u.clienteId(), g.getId(), null, li.loteId(), li.cantidad()));
        }
        return armarDetalle(g);
    }

    // ------------------------------------------------------------------ cambios

    @Transactional
    public GuiaDetalle anular(UUID guiaId, String motivo) {
        GuiaMovilizacion g = buscar(guiaId);
        acceso.verificarEscritura(g.getEstablecimientoId());
        if (!g.isAnulada()) {
            Ventas v = ventas(g.getClienteId(), List.of(g.getId()));
            int conVenta = v.animales().getOrDefault(g.getId(), Set.of()).size()
                    + v.lotes().getOrDefault(g.getId(), Map.of()).size();
            if (conVenta > 0) {
                throw conflicto(g.getMotivo() == GuiaMovilizacion.Motivo.TRASLADO
                        ? "Hay traslados registrados con esta guía: anúlalos primero"
                        : "Hay ventas registradas con esta guía: anúlalas primero");
            }
            g.anular(motivo.trim());
        }
        return armarDetalle(g);
    }

    /** Foto o PDF de la guía impresa; reemplaza al anterior. */
    @Transactional
    public GuiaDetalle adjuntarDocumento(UUID guiaId, byte[] datos) {
        GuiaMovilizacion g = buscar(guiaId);
        UsuarioActual u = acceso.verificarEscritura(g.getEstablecimientoId());
        if (g.isAnulada()) {
            throw conflicto("La guía está anulada");
        }
        Archivo a = archivos.guardarDocumento(u, g.getEstablecimientoId(), Archivo.Proposito.GUIA, datos);
        g.adjuntarDocumento(a.getId());
        return armarDetalle(g);
    }

    // ------------------------------------------------------------------ armado

    private GuiaDetalle armarDetalle(GuiaMovilizacion g) {
        List<GuiaMovilizacionItem> its = items.findByClienteIdAndGuiaIdIn(g.getClienteId(), List.of(g.getId()));
        Ventas v = ventas(g.getClienteId(), List.of(g.getId()));
        Conteo c = contar(g, its, v);

        Set<UUID> idsAnimales = its.stream().map(GuiaMovilizacionItem::getAnimalId).filter(java.util.Objects::nonNull)
                .collect(Collectors.toCollection(LinkedHashSet::new));
        Set<UUID> vendidos = v.animales().getOrDefault(g.getId(), Set.of());
        List<AnimalGuia> animalesGuia = idsAnimales.isEmpty() ? List.of()
                : animales.findByClienteIdAndIdIn(g.getClienteId(), idsAnimales).stream()
                        .sorted(Comparator.comparing(Animal::getIdentificacion))
                        .map(a -> new AnimalGuia(AnimalRef.de(a), vendidos.contains(a.getId())))
                        .toList();

        Map<UUID, Lote> lotesPorId = lotes.findAllById(its.stream().map(GuiaMovilizacionItem::getLoteId)
                        .filter(java.util.Objects::nonNull).toList()).stream()
                .filter(l -> l.getClienteId().equals(g.getClienteId()))
                .collect(Collectors.toMap(Lote::getId, Function.identity()));
        Map<UUID, Integer> vendidosLote = v.lotes().getOrDefault(g.getId(), Map.of());
        List<LoteGuia> lotesGuia = its.stream().filter(i -> i.getLoteId() != null)
                .map(i -> new LoteGuia(i.getLoteId(),
                        lotesPorId.containsKey(i.getLoteId()) ? lotesPorId.get(i.getLoteId()).getCodigo() : null,
                        i.getCantidad(), vendidosLote.getOrDefault(i.getLoteId(), 0)))
                .toList();

        String documentoTipo = g.getDocumentoId() == null ? null
                : archivos.tipos(List.of(g.getDocumentoId())).get(g.getDocumentoId());
        List<Certificado> certificados = g.getCertificados().stream()
                .map(m -> new Certificado(GuiasDtos.TipoCertificado.valueOf((String) m.get("tipo")),
                        (String) m.get("numero"), m.get("fecha") == null ? null : LocalDate.parse((String) m.get("fecha"))))
                .toList();
        return new GuiaDetalle(g.getId(), g.getEstablecimientoId(), g.getNumero(), g.getMotivo(), g.getEmitida(),
                g.getVence(), g.getDestino(), estado(g, c, LocalDate.now(Periodo.ZONA)), c.cabezas(), c.vendidos(),
                g.getDocumentoId(), documentoTipo, g.getDestinoRif(), g.getDestinoUbicacion(), g.getTransportista(),
                g.getPlaca(), certificados, g.getObservacion(), g.getMotivoAnulacion(), g.getCreadoEn(),
                animalesGuia, lotesGuia);
    }

    private record Conteo(int cabezas, int vendidos) {
    }

    private static Conteo contar(GuiaMovilizacion g, List<GuiaMovilizacionItem> its, Ventas v) {
        int cabezas = its.stream().mapToInt(GuiaMovilizacionItem::getCantidad).sum();
        Map<UUID, Integer> porLote = v.lotes().getOrDefault(g.getId(), Map.of());
        // Lo vendido de cada lote no pasa de lo amparado (por si acaso).
        int vendidosLotes = its.stream().filter(i -> i.getLoteId() != null)
                .mapToInt(i -> Math.min(i.getCantidad(), porLote.getOrDefault(i.getLoteId(), 0))).sum();
        return new Conteo(cabezas, v.animales().getOrDefault(g.getId(), Set.of()).size() + vendidosLotes);
    }

    private static Estado estado(GuiaMovilizacion g, Conteo c, LocalDate hoy) {
        if (g.isAnulada()) {
            return Estado.ANULADA;
        }
        if (c.cabezas() > 0 && c.vendidos() >= c.cabezas()) {
            return Estado.USADA;
        }
        return hoy.isAfter(g.getVence()) ? Estado.VENCIDA : Estado.VIGENTE;
    }

    private Map<UUID, List<GuiaMovilizacionItem>> itemsPorGuia(UUID clienteId, List<GuiaMovilizacion> lista) {
        if (lista.isEmpty()) {
            return Map.of();
        }
        return items.findByClienteIdAndGuiaIdIn(clienteId, lista.stream().map(GuiaMovilizacion::getId).toList())
                .stream().collect(Collectors.groupingBy(GuiaMovilizacionItem::getGuiaId));
    }

    /**
     * Ventas vigentes (no anuladas) hechas con cada guía: animales vendidos y cantidad por lote.
     * En una guía de TRASLADO, los animales trasladados con ella cuentan igual.
     */
    private record Ventas(Map<UUID, Set<UUID>> animales, Map<UUID, Map<UUID, Integer>> lotes) {
    }

    private Ventas ventas(UUID clienteId, List<UUID> guiaIds) {
        if (guiaIds.isEmpty()) {
            return new Ventas(Map.of(), Map.of());
        }
        List<String> ids = guiaIds.stream().map(UUID::toString).toList();
        Map<UUID, Set<UUID>> porAnimal = new HashMap<>();
        jdbc.sql("""
                        SELECT e.datos ->> 'guiaId', e.animal_id FROM evento_animal e
                        WHERE e.cliente_id = :cliente AND e.tipo IN ('VENTA', 'TRASLADO')
                          AND e.datos ->> 'guiaId' IN (:ids)
                          AND NOT EXISTS (
                              SELECT 1 FROM evento_animal an
                              WHERE an.cliente_id = e.cliente_id AND an.animal_id = e.animal_id
                                AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)""")
                .param("cliente", clienteId)
                .param("ids", ids)
                .query((rs, n) -> {
                    porAnimal.computeIfAbsent(UUID.fromString(rs.getString(1)), k -> new HashSet<>())
                            .add(rs.getObject(2, UUID.class));
                    return null;
                }).list();
        Map<UUID, Map<UUID, Integer>> porLote = new HashMap<>();
        jdbc.sql("""
                        SELECT e.datos ->> 'guiaId', e.lote_id, sum(e.cantidad)::int FROM evento_lote e
                        WHERE e.cliente_id = :cliente AND e.tipo IN ('VENTA', 'TRASLADO', 'DIVISION') AND e.datos ->> 'guiaId' IN (:ids)
                          AND NOT EXISTS (
                              SELECT 1 FROM evento_lote an
                              WHERE an.cliente_id = e.cliente_id AND an.lote_id = e.lote_id
                                AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
                        GROUP BY 1, 2""")
                .param("cliente", clienteId)
                .param("ids", ids)
                .query((rs, n) -> {
                    porLote.computeIfAbsent(UUID.fromString(rs.getString(1)), k -> new HashMap<>())
                            .put(rs.getObject(2, UUID.class), rs.getInt(3));
                    return null;
                }).list();
        return new Ventas(porAnimal, porLote);
    }

    // ------------------------------------------------------------------ auxiliares

    private GuiaMovilizacion buscar(UUID id) {
        return guias.findByIdAndClienteId(id, UsuarioActual.requerido().clienteId())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Guía no encontrada"));
    }

    private static String vacio(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    private static ResponseStatusException conflicto(String mensaje) {
        return new ResponseStatusException(HttpStatus.CONFLICT, mensaje);
    }
}
