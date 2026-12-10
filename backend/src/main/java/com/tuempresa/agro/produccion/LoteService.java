package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.HashMap;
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

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.establecimiento.Establecimiento;
import com.tuempresa.agro.finanzas.CategoriaGasto;
import com.tuempresa.agro.finanzas.Destino;
import com.tuempresa.agro.finanzas.ImputacionGastos;
import com.tuempresa.agro.produccion.EventoLote.Tipo;
import com.tuempresa.agro.produccion.LoteDtos.DivisionLoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.EconomiaLote;
import com.tuempresa.agro.produccion.LoteDtos.RubroLote;
import com.tuempresa.agro.produccion.LoteDtos.EventoLoteDto;
import com.tuempresa.agro.produccion.LoteDtos.EventoLoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.Indicadores;
import com.tuempresa.agro.produccion.LoteDtos.LoteDetalle;
import com.tuempresa.agro.produccion.LoteDtos.LoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.LoteResumen;
import com.tuempresa.agro.produccion.ProduccionDtos.RazaDto;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Manejo por lote (porcinos de levante/engorde, aves y patos). Mismo modelo
 * que los animales: eventos inmutables con id del cliente (idempotentes) y
 * proyección recalculada desde el historial completo.
 */
@Service
public class LoteService {

    private static final Duration TOLERANCIA_FUTURO = Duration.ofMinutes(10);

    /** Especies de postura: el lote es de POSTURA o LEVANTE (pollitas). */
    private static final Set<String> ESPECIES_POSTURA = Set.of("AVE_POSTURA", "PATO_PONEDOR");

    private static final Set<String> DATOS_APLICACION = Set.of(
            "productoId", "producto", "dosis", "unidad", "via", "proximaDosis", "aplicadoPor", "motivo",
            ProyeccionLote.DATO_RETIRO_CARNE, ProyeccionLote.DATO_RETIRO_HUEVO, "costoUsd");

    static final String DATO_LOTE_NUEVO = "loteNuevoId";
    static final String DATO_LOTE_ORIGEN = "origenLoteId";

    private static final Map<Tipo, Set<String>> DATOS_PERMITIDOS = Map.ofEntries(
            Map.entry(Tipo.MORTALIDAD, Set.of("causa", ProyeccionLote.DATO_MACHOS)),
            Map.entry(Tipo.DESCARTE, Set.of("motivo", ProyeccionLote.DATO_MACHOS)),
            Map.entry(Tipo.VENTA, Set.of("precioUsd", "comprador", GuiasDeVenta.DATO_NUMERO, GuiasDeVenta.DATO_GUIA,
                    ProyeccionLote.DATO_MACHOS)),
            Map.entry(Tipo.ALIMENTO, Set.of("alimento")),
            Map.entry(Tipo.PRODUCCION_HUEVOS, Set.of("rotos", ProyeccionLote.DATO_INCUBABLES)),
            Map.entry(Tipo.INCUBACION, Set.of(ProyeccionLote.DATO_METODO, ProyeccionLote.DATO_COMPRADOS, "cluecas")),
            // loteId, loteCodigo y loteNuevo (el lote al que entraron) los pone el backend.
            Map.entry(Tipo.ECLOSION, Set.of(ProyeccionLote.DATO_INCUBACION, ProyeccionLote.DATO_INFERTILES,
                    "loteId", "codigoLote", "proposito", "ubicacion", "pesoPromedioKg", "precioUsd", "comprador",
                    GuiasDeVenta.DATO_NUMERO)),
            Map.entry(Tipo.VENTA_HUEVOS, Set.of("precioUsd", "comprador")),
            Map.entry(Tipo.VACUNACION, DATOS_APLICACION),
            Map.entry(Tipo.TRATAMIENTO, DATOS_APLICACION),
            Map.entry(Tipo.ANULACION, Set.of(ProyeccionLote.DATO_EVENTO_ANULADO, "motivo")),
            // origenId y los nombres de las fincas los pone el backend.
            Map.entry(Tipo.TRASLADO, Set.of(ProyeccionLote.DATO_DESTINO, ProyeccionLote.DATO_UBICACION,
                    GuiasDeVenta.DATO_GUIA, GuiasDeVenta.DATO_NUMERO)));

    private final AccesoEstablecimiento acceso;
    private final LoteRepository lotes;
    private final EventoLoteRepository eventos;
    private final EspecieRepository especies;
    private final RazaRepository razas;
    private final JdbcClient jdbc;
    private final ImputacionGastos imputacion;
    private final GuiasDeVenta guias;
    private final EntityManager em;

    public LoteService(AccesoEstablecimiento acceso, LoteRepository lotes, EventoLoteRepository eventos,
                       EspecieRepository especies, RazaRepository razas, JdbcClient jdbc,
                       ImputacionGastos imputacion, GuiasDeVenta guias, EntityManager em) {
        this.guias = guias;
        this.acceso = acceso;
        this.lotes = lotes;
        this.eventos = eventos;
        this.especies = especies;
        this.razas = razas;
        this.jdbc = jdbc;
        this.imputacion = imputacion;
        this.em = em;
    }

    // ------------------------------------------------------------------ consultas

    @Transactional(readOnly = true)
    public List<LoteResumen> listar(UUID establecimientoId, boolean incluirCerrados) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        List<Lote> lista = incluirCerrados
                ? lotes.findByClienteIdAndEstablecimientoIdOrderByFechaIngresoDesc(u.clienteId(), establecimientoId)
                : lotes.findByClienteIdAndEstablecimientoIdAndEstadoOrderByFechaIngresoDesc(
                        u.clienteId(), establecimientoId, Lote.Estado.ACTIVO);
        Map<Short, Especie> esp = especies.findAll().stream().collect(Collectors.toMap(Especie::getId, Function.identity()));
        Map<Integer, Raza> rz = razas.findAllById(lista.stream().map(Lote::getRazaId).filter(java.util.Objects::nonNull)
                .collect(Collectors.toSet())).stream().collect(Collectors.toMap(Raza::getId, Function.identity()));
        LocalDate hoy = LocalDate.now(AnimalService.ZONA);
        return lista.stream().map(l -> resumen(l, esp.get(l.getEspecieId()), rz.get(l.getRazaId()), hoy)).toList();
    }

    @Transactional(readOnly = true)
    public LoteDetalle detalle(UUID loteId) {
        Lote l = buscar(loteId);
        acceso.verificarLectura(l.getEstablecimientoId());
        return armarDetalle(l);
    }

    // ------------------------------------------------------------------ alta

    @Transactional
    public LoteDetalle crear(UUID establecimientoId, LoteRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (r.id() != null) {
            var previo = lotes.findByIdAndClienteId(r.id(), u.clienteId());
            if (previo.isPresent()) {
                return armarDetalle(previo.get()); // reintento de un alta hecha sin señal
            }
        }
        Especie especie = especies.findById(r.especieId()).orElseThrow(() -> invalido("Especie inexistente"));
        if (!especie.isManejoLote()) {
            throw invalido(especie.getNombre() + " se maneja por animal individual, no por lote");
        }
        validarProposito(especie, r.proposito());
        int machos = r.machos() == null ? 0 : r.machos();
        if (machos > 0 && !r.proposito().conGallos()) {
            throw invalido("Los gallos se cuentan en los lotes de reproductoras o de patio");
        }
        if (machos > r.cantidad()) {
            throw invalido("Los gallos no pueden ser más que las aves que entran");
        }
        if (r.razaId() != null) {
            razas.findById(r.razaId())
                    .filter(rz -> rz.getEspecieId().equals(r.especieId())
                            && (rz.getClienteId() == null || rz.getClienteId().equals(u.clienteId())))
                    .orElseThrow(() -> invalido("Raza inexistente para esta especie"));
        }
        String codigo = r.codigo().trim();
        if (lotes.existeCodigo(establecimientoId, codigo)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe el lote " + codigo + " en esta finca");
        }
        Instant fecha = r.fechaIngreso() != null ? r.fechaIngreso() : Instant.now();
        validarNoFutura(fecha);

        Lote l = new Lote(r.id(), u.clienteId(), establecimientoId, r.especieId(), r.razaId(), codigo, r.proposito(),
                r.ubicacion() == null || r.ubicacion().isBlank() ? null : r.ubicacion().trim(), fecha,
                r.edadIngresoDias() != null ? r.edadIngresoDias() : 0);
        em.persist(l);
        em.persist(new EventoLote(null, fecha, l, Tipo.INGRESO, r.cantidad(), r.pesoPromedioKg(),
                machos > 0 ? Map.of(ProyeccionLote.DATO_MACHOS, machos) : Map.of(), r.observacion(), u.id()));
        em.flush();
        recalcular(l, List.of());
        return armarDetalle(l);
    }

    // ------------------------------------------------------------------ eventos

    @Transactional
    public LoteDetalle registrarEvento(UUID loteId, EventoLoteRequest r) {
        Lote l = buscar(loteId);
        UsuarioActual u = acceso.verificarEscritura(l.getEstablecimientoId());

        if (r.id() != null) {
            var previo = eventos.findFirstByClienteIdAndId(u.clienteId(), r.id());
            if (previo.isPresent()) {
                if (!previo.get().getLoteId().equals(l.getId())) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese id de evento ya existe en otro lote");
                }
                return armarDetalle(l);
            }
        }

        Tipo tipo = r.tipo();
        if (tipo == Tipo.INGRESO) {
            throw invalido("El ingreso se registra al crear el lote");
        }
        if (tipo == Tipo.DIVISION) {
            throw invalido("La división se registra con «Partir el lote»");
        }
        if (tipo == Tipo.INCORPORACION) {
            throw invalido("Los animales entran al lote con el destete de la cerda o con un nacimiento");
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        validarNoFutura(fecha);
        if (fecha.isBefore(l.getFechaIngreso())) {
            throw invalido("La fecha es anterior al ingreso del lote");
        }
        // Cerrado el lote todavía se pueden vender los huevos que quedaron.
        if (l.getEstado() == Lote.Estado.CERRADO && tipo != Tipo.ANULACION && tipo != Tipo.VENTA_HUEVOS
                && tipo != Tipo.ECLOSION && fecha.isAfter(l.getFechaCierre())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote ya está cerrado (no le quedan animales)");
        }

        Map<String, Object> datos = filtrarDatos(tipo, r.datos());
        validarPorTipo(l, tipo, r, datos, fecha);

        // El traslado lleva el lote entero: la cantidad es informativa (para la guía y el historial).
        Integer cantidad = tipo == Tipo.TRASLADO ? Integer.valueOf(l.getCantidadActual()) : r.cantidad();
        UUID id = r.id() != null ? r.id() : UUID.randomUUID();
        if (tipo == Tipo.ECLOSION) {
            eclosionar(l, id, fecha, cantidad == null ? 0 : cantidad, datos, u);
        }
        EventoLote nuevo = new EventoLote(id, fecha, l, tipo, cantidad, r.kg(), datos, r.observacion(), u.id());
        ProyeccionLote.Estado estado = recalcular(l, List.of(nuevo)); // valida el saldo antes de guardar
        if (estado.ventasEnRetiroCarne().contains(nuevo.getId())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese día el lote estaba en período de retiro de "
                    + "carne por un medicamento aplicado: no se puede vender para consumo");
        }
        if (estado.ventasEnRetiro().contains(nuevo.getId())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese día el lote estaba en retiro de huevo "
                    + "por un tratamiento: sus huevos no se pueden vender para consumo");
        }
        if (estado.ventasSinAptos().contains(nuevo.getId())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "No hay tantos huevos aptos para la venta: "
                    + "los recogidos durante el retiro (hasta el " + estado.retiroHuevoHasta() + ") se descartan");
        }
        em.persist(nuevo);
        if (tipo == Tipo.ANULACION) {
            anularLoteNuevoSiEsDivision(l, datos, u, fecha);
        }
        return armarDetalle(l);
    }

    // ------------------------------------------------------------------ incubación (aves)

    /**
     * Nacimiento de una incubación del lote: los nacidos entran a un lote nuevo
     * (de levante, engorde, postura…), a uno abierto o al mismo lote (las
     * criollas de patio crían con la clueca), o se venden al nacer. Completa los
     * datos del evento con el lote al que entraron.
     */
    private void eclosionar(Lote l, UUID id, Instant fecha, int nacidos, Map<String, Object> datos, UsuarioActual u) {
        Object incId = datos.get(ProyeccionLote.DATO_INCUBACION);
        if (incId == null) {
            throw invalido("Indica la incubación que nació");
        }
        UUID incubacionId = uuid(incId.toString());
        ProyeccionLote.Incubacion inc = ProyeccionLote.calcular(
                        eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId()))
                .incubaciones().stream().filter(i -> i.id().equals(incubacionId)).findFirst()
                .orElseThrow(() -> invalido("La incubación no es de este lote o está anulada"));
        if (inc.eclosionId() != null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Esa incubación ya tiene su nacimiento registrado");
        }
        if (!fecha.isAfter(inc.fecha())) {
            throw invalido("El nacimiento tiene que ser posterior a la puesta a incubar");
        }
        if (nacidos > inc.huevos()) {
            throw invalido("Nacieron más pollitos que huevos puestos (" + inc.huevos() + ")");
        }
        Object inf = datos.get(ProyeccionLote.DATO_INFERTILES);
        if (inf != null) {
            double n = numero(inf, "infértiles");
            if (n < 0 || n != Math.rint(n) || n > inc.huevos() - nacidos) {
                throw invalido("Los infértiles van de 0 a " + (inc.huevos() - nacidos) + " (puestos − nacidos)");
            }
            datos.put(ProyeccionLote.DATO_INFERTILES, (int) n);
        }
        Object precio = datos.get("precioUsd");
        Object destinoId = datos.get("loteId");
        if (nacidos == 0) {
            if (precio != null || destinoId != null) {
                throw invalido("Sin nacidos no hay lote ni venta");
            }
            for (String k : List.of("codigoLote", "proposito", "ubicacion", "pesoPromedioKg", "comprador",
                    GuiasDeVenta.DATO_NUMERO)) {
                datos.remove(k);
            }
            return;
        }
        if (precio != null) {
            if (destinoId != null) {
                throw invalido("Los vendidos al nacer no entran a otro lote");
            }
            if (numero(precio, "precio") < 0) {
                throw invalido("El precio no puede ser negativo");
            }
        }
        BigDecimal peso = null;
        Object p = datos.get("pesoPromedioKg");
        if (p != null) {
            peso = new BigDecimal(p.toString());
            if (peso.signum() <= 0 || peso.compareTo(BigDecimal.valueOf(5)) > 0) {
                throw invalido("El peso al nacer es por pollito, en kg (0,04 = 40 g)");
            }
        }
        Lote.Proposito proposito = null;
        if (datos.get("proposito") != null) {
            try {
                proposito = Lote.Proposito.valueOf(datos.get("proposito").toString());
            } catch (IllegalArgumentException e) {
                throw invalido("Propósito inválido: " + datos.get("proposito"));
            }
        }
        Object cod = datos.remove("codigoLote");
        String codigo = cod != null && !cod.toString().isBlank() ? cod.toString().trim()
                : recortar(l.getCodigo(), 29) + "-N" + fecha.atZone(AnimalService.ZONA).toLocalDate()
                        .format(java.time.format.DateTimeFormatter.BASIC_ISO_DATE);
        Map<String, Object> entrada = new HashMap<>();
        entrada.put(ProyeccionLote.DATO_INCUBACION, incubacionId.toString());
        entrada.put("reproductorasId", l.getId().toString());
        entrada.put("reproductoras", l.getCodigo());
        CamadaEnLote destino = recibirCrias(l.getClienteId(), l.getEstablecimientoId(), l.getEspecieId(),
                l.getRazaId(), id, fecha, nacidos, peso, destinoId == null ? null : uuid(destinoId.toString()),
                codigo, proposito, (String) datos.get("ubicacion"), 0, entrada,
                "Nacidos en el lote " + l.getCodigo(), u);
        datos.put("loteId", destino.lote().getId().toString());
        datos.put("loteCodigo", destino.lote().getCodigo());
        datos.put("loteNuevo", destino.nuevo());
        if (precio != null) {
            Map<String, Object> venta = new HashMap<>();
            venta.put("precioUsd", precio);
            if (datos.get("comprador") != null) {
                venta.put("comprador", datos.get("comprador"));
            }
            if (datos.get(GuiasDeVenta.DATO_NUMERO) != null) {
                venta.put(GuiasDeVenta.DATO_NUMERO, datos.get(GuiasDeVenta.DATO_NUMERO));
            }
            venderCamada(destino.lote(), id, fecha, nacidos, venta);
        }
    }

    private static String recortar(String s, int max) {
        return s.length() <= max ? s : s.substring(0, max);
    }

    /** Propósitos que admite cada especie de lote. */
    static void validarProposito(Especie especie, Lote.Proposito p) {
        short id = especie.getId();
        if (!Especie.esAve(id)) {
            if (p != Lote.Proposito.ENGORDE && p != Lote.Proposito.LEVANTE) {
                throw invalido(especie.getNombre() + ": el lote es de engorde o de levante");
            }
            return;
        }
        boolean postura = ESPECIES_POSTURA.contains(especie.getCodigo());
        if (postura && p == Lote.Proposito.ENGORDE) {
            throw invalido(especie.getNombre() + ": el lote es de postura, levante, reproductoras o patio");
        }
        if (!postura && p == Lote.Proposito.POSTURA) {
            throw invalido(especie.getNombre() + ": el lote es de engorde, levante, reproductoras o patio");
        }
    }

    // ------------------------------------------------------------------ división

    /**
     * Parte del lote pasa a un lote nuevo, en esta finca o en otra propia (así se
     * traslada una parte). El lote de origen registra una DIVISION (salida) y el
     * nuevo nace con su INGRESO: misma especie, raza y propósito, la edad y el
     * peso promedio de ese día, y el retiro sanitario que estuviera vigente.
     */
    @Transactional
    public LoteDetalle partir(UUID loteId, DivisionLoteRequest r) {
        Lote l = buscar(loteId);
        UsuarioActual u = acceso.verificarEscritura(l.getEstablecimientoId());
        var previo = lotes.findByIdAndClienteId(r.id(), u.clienteId());
        if (previo.isPresent()) {
            boolean deEste = eventos.findFirstByClienteIdAndId(u.clienteId(), idDivision(r.id()))
                    .filter(e -> e.getLoteId().equals(l.getId())).isPresent();
            if (!deEste) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese id de lote ya existe");
            }
            return armarDetalle(previo.get()); // reintento sin señal
        }

        if (l.getEstado() != Lote.Estado.ACTIVO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote está cerrado: no tiene animales que separar");
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        validarNoFutura(fecha);
        if (fecha.isBefore(l.getFechaIngreso())) {
            throw invalido("La fecha es anterior al ingreso del lote");
        }
        List<EventoLote> historial =
                eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId());
        Instant ultimoTraslado = ProyeccionLote.calcular(historial).ultimoTraslado();
        if (ultimoTraslado != null && !fecha.isAfter(ultimoTraslado)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote se trasladó el "
                    + ultimoTraslado.atZone(AnimalService.ZONA).toLocalDate() + ": la división tiene que ser posterior");
        }
        int machos = r.machos() == null ? 0 : r.machos();
        if (machos > r.cantidad()) {
            throw invalido("Los gallos no pueden ser más que los separados");
        }
        if (machos > 0 && !l.getProposito().conGallos()) {
            throw invalido("Este lote no lleva gallos");
        }
        if (r.cantidad() >= l.getCantidadActual()) {
            throw invalido("Quedarían 0 animales en el lote" + (r.destinoId() != null
                    ? ": para llevar el lote entero a otra finca usa el traslado" : ""));
        }
        UUID origen = l.getEstablecimientoId();
        UUID destino = r.destinoId() == null ? origen : r.destinoId();
        boolean otraFinca = !destino.equals(origen);
        if (otraFinca) {
            acceso.verificarEscritura(destino);
        } else if (r.guiaId() != null) {
            throw invalido("La guía de movilización es para llevarlos a otra finca");
        }
        String codigo = r.codigo().trim();
        if (lotes.existeCodigo(destino, codigo)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe el lote " + codigo
                    + (otraFinca ? " en la finca de destino" : " en esta finca"));
        }

        LocalDate dia = fecha.atZone(AnimalService.ZONA).toLocalDate();
        Map<String, Object> salida = new HashMap<>();
        salida.put(DATO_LOTE_NUEVO, r.id().toString());
        salida.put("codigoNuevo", codigo);
        if (machos > 0) {
            salida.put(ProyeccionLote.DATO_MACHOS, machos);
        }
        if (otraFinca) {
            salida.put(ProyeccionLote.DATO_DESTINO, destino.toString());
            salida.put(ProyeccionLote.DATO_ORIGEN, origen.toString());
            salida.put("fincaDestino", em.find(Establecimiento.class, destino).getNombre());
            if (r.guiaId() != null) {
                salida.put(GuiasDeVenta.DATO_GUIA, r.guiaId().toString());
                salida.put(GuiasDeVenta.DATO_NUMERO, guias.validarTrasladoLote(l.getClienteId(), origen,
                        r.guiaId().toString(), l.getId(), r.cantidad(), dia));
            }
        }
        BigDecimal peso = ProyeccionLote.pesoAl(historial, fecha);
        EventoLote division = new EventoLote(idDivision(r.id()), fecha, l, Tipo.DIVISION, r.cantidad(),
                peso == null ? null : peso.multiply(BigDecimal.valueOf(r.cantidad())), salida, r.observacion(), u.id());
        recalcular(l, List.of(division)); // valida que alcancen los animales en esa fecha
        em.persist(division);

        // El retiro sanitario vigente ese día sigue a los animales.
        ProyeccionLote.Estado alDia = ProyeccionLote.calcular(
                historial.stream().filter(e -> !e.getFecha().isAfter(fecha)).toList());
        Map<String, Object> entrada = new HashMap<>();
        entrada.put(DATO_LOTE_ORIGEN, l.getId().toString());
        entrada.put("origenCodigo", l.getCodigo());
        if (machos > 0) {
            entrada.put(ProyeccionLote.DATO_MACHOS, machos);
        }
        if (otraFinca) {
            entrada.put("fincaOrigen", em.find(Establecimiento.class, origen).getNombre());
        }
        if (alDia.retiroCarneHasta() != null && !alDia.retiroCarneHasta().isBefore(dia)) {
            entrada.put(ProyeccionLote.DATO_RETIRO_CARNE, alDia.retiroCarneHasta().toString());
        }
        if (alDia.retiroHuevoHasta() != null && !alDia.retiroHuevoHasta().isBefore(dia)) {
            entrada.put(ProyeccionLote.DATO_RETIRO_HUEVO, alDia.retiroHuevoHasta().toString());
        }
        String ubicacion = r.ubicacion() == null || r.ubicacion().isBlank() ? null : r.ubicacion().trim();
        int edad = l.getEdadIngresoDias()
                + (int) ChronoUnit.DAYS.between(l.getFechaIngreso().atZone(AnimalService.ZONA).toLocalDate(), dia);
        Lote nuevo = new Lote(r.id(), l.getClienteId(), destino, l.getEspecieId(), l.getRazaId(), codigo,
                l.getProposito(), ubicacion, fecha, Math.min(edad, 3650));
        em.persist(nuevo);
        em.persist(new EventoLote(null, fecha, nuevo, Tipo.INGRESO, r.cantidad(), peso, entrada,
                "Separado del lote " + l.getCodigo(), u.id()));
        em.flush();
        recalcular(nuevo, List.of());
        return armarDetalle(nuevo);
    }

    // ------------------------------------------------------------------ camadas (destete de cerdas)

    static final String DATO_MADRE = "madreId";

    /** Lote al que fue una camada destetada. */
    public record CamadaEnLote(Lote lote, boolean nuevo) {
    }

    /**
     * Los lechones destetados de una cerda entran a un lote: a uno abierto de la
     * misma finca y especie (INCORPORACION) o a uno nuevo (INGRESO). Los ids se
     * derivan del id del destete: reenviarlo no duplica. Lo llama
     * {@link AnimalService} dentro de la transacción del destete.
     */
    @Transactional(propagation = org.springframework.transaction.annotation.Propagation.MANDATORY)
    public CamadaEnLote recibirCamada(Animal madre, UUID desteteId, Instant fecha, int cantidad, BigDecimal pesoKg,
                                      UUID loteId, String codigo, Lote.Proposito proposito, String ubicacion,
                                      int edadDias, UsuarioActual u) {
        Map<String, Object> datos = new HashMap<>();
        datos.put(DATO_MADRE, madre.getId().toString());
        datos.put("madre", madre.getIdentificacion());
        datos.put("desteteId", desteteId.toString());
        return recibirCrias(madre.getClienteId(), madre.getEstablecimientoId(), madre.getEspecieId(),
                madre.getRaza() == null ? null : madre.getRaza().getId(), desteteId, fecha, cantidad, pesoKg, loteId,
                codigo, proposito, ubicacion, edadDias, datos, "Camada de la cerda " + madre.getIdentificacion(), u);
    }

    /**
     * Crías que entran a un lote abierto de la misma finca y especie
     * (INCORPORACION) o a uno nuevo (INGRESO). Los ids se derivan de
     * {@code baseId} (el destete o el nacimiento): reenviar no duplica.
     */
    private CamadaEnLote recibirCrias(UUID clienteId, UUID establecimientoId, Short especieId, Integer razaId,
                                      UUID baseId, Instant fecha, int cantidad, BigDecimal pesoKg, UUID loteId,
                                      String codigo, Lote.Proposito proposito, String ubicacion, int edadDias,
                                      Map<String, Object> datos, String observacion, UsuarioActual u) {
        if (loteId != null) {
            Lote l = lotes.findByIdAndClienteId(loteId, clienteId)
                    .filter(x -> x.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> invalido("El lote no es de esta finca"));
            if (!l.getEspecieId().equals(especieId)) {
                throw invalido("El lote " + l.getCodigo() + " es de otra especie");
            }
            if (l.getEstado() != Lote.Estado.ACTIVO) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote " + l.getCodigo() + " está cerrado");
            }
            if (fecha.isBefore(l.getFechaIngreso())) {
                throw invalido("La entrada es anterior al ingreso del lote " + l.getCodigo());
            }
            Instant ultimoTraslado = ProyeccionLote.calcular(
                    eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId()))
                    .ultimoTraslado();
            if (ultimoTraslado != null && !fecha.isAfter(ultimoTraslado)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT,
                        "El lote " + l.getCodigo() + " llegó a esta finca después de esa fecha");
            }
            EventoLote entrada = new EventoLote(idDerivado(baseId, "incorporacion"), fecha, l, Tipo.INCORPORACION,
                    cantidad, pesoKg, datos, observacion, u.id());
            recalcular(l, List.of(entrada));
            em.persist(entrada);
            em.flush();
            return new CamadaEnLote(l, false);
        }
        Lote.Proposito prop = proposito == null ? Lote.Proposito.LEVANTE : proposito;
        validarProposito(especies.findById(especieId).orElseThrow(), prop);
        String cod = codigo.trim();
        if (lotes.existeCodigo(establecimientoId, cod)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe el lote " + cod + " en esta finca");
        }
        Lote l = new Lote(idDerivado(baseId, "lote"), clienteId, establecimientoId, especieId, razaId, cod, prop,
                ubicacion == null || ubicacion.isBlank() ? null : ubicacion.trim(), fecha, Math.min(edadDias, 3650));
        em.persist(l);
        em.persist(new EventoLote(null, fecha, l, Tipo.INGRESO, cantidad, pesoKg, datos, observacion, u.id()));
        em.flush();
        recalcular(l, List.of());
        return new CamadaEnLote(l, true);
    }

    /** Venta de la camada el mismo día del destete (lechones vendidos al destete). */
    @Transactional(propagation = org.springframework.transaction.annotation.Propagation.MANDATORY)
    public void venderCamada(Lote l, UUID desteteId, Instant fecha, int cantidad, Map<String, Object> datosVenta) {
        BigDecimal kg = l.getPesoPromedioKg() == null ? null
                : l.getPesoPromedioKg().multiply(BigDecimal.valueOf(cantidad));
        registrarEvento(l.getId(), new EventoLoteRequest(idDerivado(desteteId, "venta"), Tipo.VENTA, fecha, cantidad,
                kg, datosVenta, null));
    }

    /**
     * Anular el destete de una cerda: el lote nuevo queda cerrado en cero (solo si
     * no tiene otros registros) o, si fue a un lote abierto, se anula su entrada.
     */
    @Transactional(propagation = org.springframework.transaction.annotation.Propagation.MANDATORY)
    public void deshacerCamada(UUID clienteId, UUID loteId, UUID desteteId, boolean nuevo, Instant fecha,
                               UsuarioActual u) {
        deshacerEntrada(clienteId, loteId, desteteId, nuevo, fecha, u, "Se anuló el destete de la cerda");
    }

    private void deshacerEntrada(UUID clienteId, UUID loteId, UUID desteteId, boolean nuevo, Instant fecha,
                                 UsuarioActual u, String motivo) {
        Lote l = lotes.findByIdAndClienteId(loteId, clienteId)
                .orElseThrow(() -> invalido("No se encontró el lote de la camada"));
        acceso.verificarEscritura(l.getEstablecimientoId());
        List<EventoLote> historial =
                eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(clienteId, l.getId());
        Set<String> anulados = ProyeccionLote.anulados(historial);
        EventoLote entrada;
        if (nuevo) {
            long otros = historial.stream()
                    .filter(e -> e.getTipo() != Tipo.INGRESO && e.getTipo() != Tipo.ANULACION
                            && !anulados.contains(e.getId().toString()))
                    .count();
            if (otros > 0) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote " + l.getCodigo()
                        + " ya tiene registros (venta, pesadas…): anúlalos primero en el lote");
            }
            entrada = historial.stream().filter(e -> e.getTipo() == Tipo.INGRESO).findFirst().orElseThrow();
        } else {
            UUID id = idDerivado(desteteId, "incorporacion");
            entrada = historial.stream().filter(e -> e.getId().equals(id)).findFirst()
                    .orElseThrow(() -> invalido("No se encontró la entrada de la camada en el lote"));
        }
        if (anulados.contains(entrada.getId().toString())) {
            return;
        }
        Instant cuando = fecha.isBefore(entrada.getFecha()) ? entrada.getFecha() : fecha;
        EventoLote anulacion = new EventoLote(null, cuando, l, Tipo.ANULACION, null, null,
                Map.of(ProyeccionLote.DATO_EVENTO_ANULADO, entrada.getId().toString(),
                        "motivo", motivo),
                null, u.id());
        List<EventoLote> conAnulacion = new ArrayList<>(historial);
        conAnulacion.add(anulacion);
        try {
            ProyeccionLote.aplicar(l, conAnulacion);
        } catch (ProyeccionLote.SaldoNegativo e) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "No se pueden sacar esos animales del lote "
                    + l.getCodigo() + ": " + e.getMessage());
        }
        em.persist(anulacion);
    }

    static UUID idDerivado(UUID base, String sufijo) {
        return UUID.nameUUIDFromBytes((base + ":" + sufijo).getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /** Id del evento DIVISION a partir del id del lote nuevo: reenviar no duplica. */
    private static UUID idDivision(UUID loteNuevoId) {
        return UUID.nameUUIDFromBytes((loteNuevoId + ":division").getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /**
     * Anular una división solo se puede si el lote nuevo no tiene más registros
     * que su ingreso: los animales vuelven y el lote nuevo queda cerrado en cero.
     */
    private Lote loteNuevoDeDivision(Lote l, EventoLote division) {
        UUID nuevoId = uuid(division.dato(DATO_LOTE_NUEVO));
        Lote nuevo = lotes.findByIdAndClienteId(nuevoId, l.getClienteId())
                .orElseThrow(() -> invalido("No se encontró el lote que salió de la división"));
        acceso.verificarEscritura(nuevo.getEstablecimientoId());
        long otros = eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), nuevoId)
                .stream().filter(e -> e.getTipo() != Tipo.INGRESO).count();
        if (otros > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote " + nuevo.getCodigo()
                    + " ya tiene registros: anúlalos primero o registra allí lo que corresponda");
        }
        return nuevo;
    }

    private void anularLoteNuevoSiEsDivision(Lote l, Map<String, Object> datos, UsuarioActual u, Instant fecha) {
        EventoLote original = eventos.findFirstByClienteIdAndId(l.getClienteId(),
                uuid(datos.get(ProyeccionLote.DATO_EVENTO_ANULADO).toString())).orElseThrow();
        if (original.getTipo() == Tipo.ECLOSION && original.dato("loteId") != null) {
            em.flush();
            deshacerEntrada(l.getClienteId(), uuid(original.dato("loteId")), original.getId(),
                    Boolean.parseBoolean(original.dato("loteNuevo")), fecha, u, "Se anuló el nacimiento");
            return;
        }
        if (original.getTipo() != Tipo.DIVISION) {
            return;
        }
        Lote nuevo = loteNuevoDeDivision(l, original);
        EventoLote ingreso = eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(),
                nuevo.getId()).getFirst();
        Instant cuando = fecha.isBefore(ingreso.getFecha()) ? ingreso.getFecha() : fecha;
        em.persist(new EventoLote(null, cuando, nuevo, Tipo.ANULACION, null, null,
                Map.of(ProyeccionLote.DATO_EVENTO_ANULADO, ingreso.getId().toString(),
                        "motivo", "Se anuló la división del lote " + l.getCodigo()),
                null, u.id()));
        em.flush();
        recalcular(nuevo, List.of());
    }

    private void validarPorTipo(Lote l, Tipo tipo, EventoLoteRequest r, Map<String, Object> datos, Instant fecha) {
        boolean deHuevos = tipo == Tipo.PRODUCCION_HUEVOS || tipo == Tipo.VENTA_HUEVOS || tipo == Tipo.INCUBACION;
        boolean conCantidad = tipo.esSalida() || deHuevos;
        if (conCantidad && r.cantidad() == null) {
            throw invalido(deHuevos ? "Indica cuántos huevos" : "Indica cuántos animales");
        }
        if (!conCantidad && tipo != Tipo.PESADA && tipo != Tipo.ECLOSION && r.cantidad() != null) {
            throw invalido("Ese registro no lleva cantidad");
        }
        boolean conKg = tipo == Tipo.PESADA || tipo == Tipo.ALIMENTO || tipo == Tipo.VENTA;
        if ((tipo == Tipo.PESADA || tipo == Tipo.ALIMENTO) && r.kg() == null) {
            throw invalido(tipo == Tipo.PESADA ? "Indica el peso promedio por animal en kg" : "Indica los kg de alimento");
        }
        if (!conKg && r.kg() != null) {
            throw invalido("Ese registro no lleva kg");
        }
        Object machos = datos.get(ProyeccionLote.DATO_MACHOS);
        if (machos != null) {
            double m = numero(machos, "gallos");
            if (!l.getProposito().conGallos()) {
                throw invalido("Este lote no lleva gallos");
            }
            if (m < 0 || m != Math.rint(m) || m > r.cantidad()) {
                throw invalido("Los gallos van de 0 a " + r.cantidad());
            }
            datos.put(ProyeccionLote.DATO_MACHOS, (int) m);
        }
        switch (tipo) {
            case PESADA -> {
                if (r.kg().compareTo(BigDecimal.valueOf(400)) > 0) {
                    throw invalido("El peso es por animal (promedio de la muestra), no el total");
                }
            }
            case PRODUCCION_HUEVOS -> {
                if (!l.getProposito().ponedor()) {
                    throw invalido("La recolección de huevos es de los lotes de postura, reproductoras o patio");
                }
                Object rotos = datos.get("rotos");
                double nRotos = rotos == null ? 0 : numero(rotos, "huevos rotos");
                if (nRotos > r.cantidad()) {
                    throw invalido("Los rotos no pueden ser más que los recogidos");
                }
                Object inc = datos.get(ProyeccionLote.DATO_INCUBABLES);
                if (inc != null) {
                    double n = numero(inc, "huevos para incubar");
                    if (!l.getProposito().conGallos()) {
                        throw invalido("Sin gallos los huevos no son fértiles: se apartan para incubar en los lotes "
                                + "de reproductoras o de patio");
                    }
                    if (n < 0 || n != Math.rint(n) || n > r.cantidad() - nRotos) {
                        throw invalido("Los huevos para incubar no pueden ser más que los sanos");
                    }
                    datos.put(ProyeccionLote.DATO_INCUBABLES, (int) n);
                }
            }
            case VENTA_HUEVOS -> {
                if (!l.getProposito().ponedor()) {
                    throw invalido("La venta de huevos es de los lotes de postura, reproductoras o patio");
                }
                Object precio = datos.get("precioUsd");
                if (precio != null && numero(precio, "precio") < 0) {
                    throw invalido("El precio no puede ser negativo");
                }
                // El retiro se valida en la proyección: cuenta el de los tratamientos anteriores a la venta.
            }
            case VENTA -> {
                LocalDate dia = fecha.atZone(AnimalService.ZONA).toLocalDate();
                // El retiro de carne se valida en la proyección (cuentan las aplicaciones anteriores a la venta).
                guias.exigirSiCorresponde(l.getClienteId(), datos);
                Object guiaId = datos.get(GuiasDeVenta.DATO_GUIA);
                if (guiaId != null) {
                    datos.put(GuiasDeVenta.DATO_NUMERO, guias.validar(l.getClienteId(), l.getEstablecimientoId(),
                            guiaId.toString(), null, l.getId(), r.cantidad(), dia));
                }
            }
            case VACUNACION, TRATAMIENTO -> aplicarProducto(l, datos, fecha);
            case INCUBACION -> {
                if (!Especie.esAve(l.getEspecieId())) {
                    throw invalido("La incubación es de los lotes de aves");
                }
                Object metodo = datos.get(ProyeccionLote.DATO_METODO);
                if (metodo == null || !Set.of("INCUBADORA", "CLUECA").contains(metodo.toString())) {
                    throw invalido("Indica si van a la incubadora o bajo una gallina clueca");
                }
                boolean comprados = Boolean.parseBoolean(String.valueOf(datos.get(ProyeccionLote.DATO_COMPRADOS)));
                if (comprados) {
                    datos.put(ProyeccionLote.DATO_COMPRADOS, true);
                } else {
                    datos.remove(ProyeccionLote.DATO_COMPRADOS);
                }
                Object cluecas = datos.get("cluecas");
                if (cluecas != null && (!"CLUECA".equals(metodo.toString()) || numero(cluecas, "cluecas") < 1)) {
                    throw invalido("Las cluecas son para la incubación natural (1 o más)");
                }
            }
            case TRASLADO -> validarTraslado(l, datos, fecha);
            case OBSERVACION -> {
                if (r.observacion() == null || r.observacion().isBlank()) {
                    throw invalido("Escribe la observación");
                }
            }
            case ANULACION -> {
                Object eventoId = datos.get(ProyeccionLote.DATO_EVENTO_ANULADO);
                if (eventoId == null) {
                    throw invalido("Indica el registro a anular");
                }
                EventoLote original = eventos.findFirstByClienteIdAndId(l.getClienteId(), uuid(eventoId.toString()))
                        .filter(e -> e.getLoteId().equals(l.getId()))
                        .orElseThrow(() -> invalido("El registro a anular no es de este lote"));
                if (original.getTipo() == Tipo.INGRESO || original.getTipo() == Tipo.ANULACION) {
                    throw invalido("No se puede anular el ingreso ni otra anulación");
                }
                if (original.getTipo() == Tipo.INCORPORACION) {
                    throw invalido(original.dato(ProyeccionLote.DATO_INCUBACION) != null
                            ? "Esa entrada se anula anulando el nacimiento en el lote " + original.dato("reproductoras")
                            : "Esa camada se anula desde el destete en la ficha de la cerda");
                }
                if (original.getTipo() == Tipo.INCUBACION) {
                    boolean nacio = ProyeccionLote.calcular(eventos
                                    .findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId()))
                            .incubaciones().stream()
                            .anyMatch(i -> i.id().equals(original.getId()) && i.eclosionId() != null);
                    if (nacio) {
                        throw new ResponseStatusException(HttpStatus.CONFLICT,
                                "Esa incubación ya tiene su nacimiento: anula primero el nacimiento");
                    }
                }
                if (original.getTipo() == Tipo.TRASLADO) {
                    validarAnulacionTraslado(l, original);
                }
                if (original.getTipo() == Tipo.DIVISION) {
                    loteNuevoDeDivision(l, original);
                }
                if (original.getTipo() == Tipo.VENTA || original.getTipo() == Tipo.VENTA_HUEVOS) {
                    guias.verificarSinNotaDeEntrega(l.getClienteId(), original.getId());
                }
            }
            default -> {
                // MORTALIDAD, DESCARTE, ALIMENTO: sin más reglas.
            }
        }
    }

    /**
     * Traslado del lote entero a otra finca propia: escritura en las dos, lote
     * activo, fecha posterior al último traslado (no se reordena la historia),
     * código libre en el destino y, si trae guía, de TRASLADO, de la finca de
     * origen, vigente y que ampare a todos los animales del lote.
     */
    private void validarTraslado(Lote l, Map<String, Object> datos, Instant fecha) {
        Object destino = datos.get(ProyeccionLote.DATO_DESTINO);
        if (destino == null) {
            throw invalido("Indica la finca de destino");
        }
        UUID destinoId = uuid(destino.toString());
        if (destinoId.equals(l.getEstablecimientoId())) {
            throw invalido("El lote ya está en esa finca");
        }
        if (l.getEstado() != Lote.Estado.ACTIVO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El lote está cerrado: no tiene animales que trasladar");
        }
        acceso.verificarEscritura(destinoId);
        Instant ultimo = ProyeccionLote.calcular(
                eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId()))
                .ultimoTraslado();
        if (ultimo != null && !fecha.isAfter(ultimo)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "El lote ya se trasladó el " + ultimo.atZone(AnimalService.ZONA).toLocalDate()
                            + ": el traslado nuevo tiene que ser posterior");
        }
        if (lotes.existeCodigo(destinoId, l.getCodigo())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "Ya existe un lote " + l.getCodigo() + " en la finca de destino");
        }
        Object ubicacion = datos.get(ProyeccionLote.DATO_UBICACION);
        if (ubicacion != null && ubicacion.toString().isBlank()) {
            datos.remove(ProyeccionLote.DATO_UBICACION);
        } else if (ubicacion != null) {
            String u = ubicacion.toString().trim();
            if (u.length() > 80) {
                throw invalido("La ubicación es muy larga (máximo 80)");
            }
            datos.put(ProyeccionLote.DATO_UBICACION, u);
        }
        datos.remove(GuiasDeVenta.DATO_NUMERO);
        Object guiaId = datos.get(GuiasDeVenta.DATO_GUIA);
        if (guiaId != null) {
            datos.put(GuiasDeVenta.DATO_NUMERO, guias.validarTrasladoLote(l.getClienteId(), l.getEstablecimientoId(),
                    guiaId.toString(), l.getId(), l.getCantidadActual(), fecha.atZone(AnimalService.ZONA).toLocalDate()));
        }
        datos.put(ProyeccionLote.DATO_DESTINO, destinoId.toString());
        datos.put(ProyeccionLote.DATO_ORIGEN, l.getEstablecimientoId().toString());
        // Nombres legibles para el historial (como el número de la guía).
        datos.put("fincaOrigen", em.find(Establecimiento.class, l.getEstablecimientoId()).getNombre());
        datos.put("fincaDestino", em.find(Establecimiento.class, destinoId).getNombre());
    }

    /** Anular un traslado devuelve el lote a la finca anterior: escritura allí y código libre. */
    private void validarAnulacionTraslado(Lote l, EventoLote traslado) {
        List<EventoLote> sin = eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId())
                .stream().filter(e -> !e.getId().equals(traslado.getId())).toList();
        UUID finca = ProyeccionLote.calcular(sin).establecimientoId();
        if (finca == null || finca.equals(l.getEstablecimientoId())) {
            return;
        }
        acceso.verificarEscritura(finca);
        if (lotes.existeCodigo(finca, l.getCodigo())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "Ya existe otro lote " + l.getCodigo() + " en la finca a la que volvería");
        }
    }

    /**
     * Copia del botiquín el nombre, el retiro (desde la fecha de aplicación) y
     * el costo (dosis total × costo por unidad). Sin producto del botiquín basta
     * el nombre.
     */
    private void aplicarProducto(Lote l, Map<String, Object> datos, Instant fecha) {
        datos.remove(ProyeccionLote.DATO_RETIRO_CARNE); // no lo manda el cliente
        datos.remove(ProyeccionLote.DATO_RETIRO_HUEVO);
        datos.remove("costoUsd");
        LocalDate dia = fecha.atZone(AnimalService.ZONA).toLocalDate();
        Object proxima = datos.get("proximaDosis");
        if (proxima != null && !LocalDate.parse(proxima.toString()).isAfter(dia)) {
            throw invalido("La próxima dosis debe ser posterior a la aplicación");
        }
        Object productoId = datos.get("productoId");
        if (productoId == null) {
            Object nombre = datos.get("producto");
            if (nombre == null || nombre.toString().isBlank()) {
                throw invalido("Indica el producto aplicado");
            }
            return;
        }
        var p = jdbc.sql("""
                        SELECT nombre, unidad, retiro_carne_dias, costo_unidad_usd, retiro_huevo_dias
                        FROM producto_sanitario WHERE id = ? AND cliente_id = ?""")
                .params(uuid(productoId.toString()), l.getClienteId())
                .query((rs, n) -> Map.<String, Object>of(
                        "nombre", rs.getString(1), "unidad", rs.getString(2), "retiro", rs.getInt(3),
                        "costo", rs.getBigDecimal(4) == null ? BigDecimal.ZERO : rs.getBigDecimal(4),
                        "retiroHuevo", rs.getInt(5)))
                .optional()
                .orElseThrow(() -> invalido("Producto inexistente"));
        datos.put("producto", p.get("nombre"));
        datos.putIfAbsent("unidad", p.get("unidad"));
        int retiro = (Integer) p.get("retiro");
        if (retiro > 0) {
            datos.put(ProyeccionLote.DATO_RETIRO_CARNE, dia.plusDays(retiro).toString());
        }
        int retiroHuevo = (Integer) p.get("retiroHuevo");
        if (retiroHuevo > 0 && l.getProposito().ponedor()) {
            datos.put(ProyeccionLote.DATO_RETIRO_HUEVO, dia.plusDays(retiroHuevo).toString());
        }
        BigDecimal costo = (BigDecimal) p.get("costo");
        Object dosis = datos.get("dosis");
        if (dosis != null && costo.signum() > 0) {
            datos.put("costoUsd", BigDecimal.valueOf(numero(dosis, "dosis")).multiply(costo)
                    .setScale(2, RoundingMode.HALF_UP));
        }
    }

    // ------------------------------------------------------------------ auxiliares

    /** Recalcula la proyección con el historial guardado más los eventos nuevos (aún sin guardar). */
    private ProyeccionLote.Estado recalcular(Lote l, List<EventoLote> nuevos) {
        List<EventoLote> historial = new ArrayList<>(
                eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId()));
        historial.addAll(nuevos);
        try {
            return ProyeccionLote.aplicar(l, historial);
        } catch (ProyeccionLote.SaldoNegativo e) {
            throw invalido(e.getMessage());
        }
    }

    private Lote buscar(UUID loteId) {
        return lotes.findByIdAndClienteId(loteId, TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Lote no encontrado"));
    }

    private static Map<String, Object> filtrarDatos(Tipo tipo, Map<String, Object> datos) {
        Map<String, Object> limpio = new HashMap<>();
        Set<String> permitidas = DATOS_PERMITIDOS.getOrDefault(tipo, Set.of());
        if (datos != null) {
            datos.forEach((k, v) -> {
                if (permitidas.contains(k) && v != null) {
                    limpio.put(k, v);
                }
            });
        }
        return limpio;
    }

    private static void validarNoFutura(Instant fecha) {
        if (fecha.isAfter(Instant.now().plus(TOLERANCIA_FUTURO))) {
            throw invalido("La fecha no puede ser futura");
        }
    }

    private static double numero(Object v, String campo) {
        try {
            return Double.parseDouble(v.toString());
        } catch (NumberFormatException e) {
            throw invalido("Valor inválido para " + campo + ": " + v);
        }
    }

    private static UUID uuid(String valor) {
        try {
            return UUID.fromString(valor);
        } catch (IllegalArgumentException e) {
            throw invalido("Identificador inválido: " + valor);
        }
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    // ------------------------------------------------------------------ respuestas

    static int edadDias(Lote l, LocalDate hoy) {
        LocalDate hasta = l.getFechaCierre() != null ? l.getFechaCierre().atZone(AnimalService.ZONA).toLocalDate() : hoy;
        return l.getEdadIngresoDias()
                + (int) ChronoUnit.DAYS.between(l.getFechaIngreso().atZone(AnimalService.ZONA).toLocalDate(), hasta);
    }

    static BigDecimal mortalidadPct(Lote l) {
        return l.getCantidadInicial() == 0 ? null
                : BigDecimal.valueOf(l.getMuertes() * 100.0 / l.getCantidadInicial()).setScale(1, RoundingMode.HALF_UP);
    }

    private static LoteResumen resumen(Lote l, Especie especie, Raza raza, LocalDate hoy) {
        return new LoteResumen(l.getId(), l.getEstablecimientoId(), l.getCodigo(), l.getEspecieId(),
                especie == null ? null : especie.getNombre(), RazaDto.de(raza), l.getProposito(), l.getUbicacion(),
                l.getEstado(), l.getFechaIngreso(), l.getFechaCierre(), edadDias(l, hoy), l.getCantidadInicial(),
                l.getCantidadActual(), l.getMuertes(), mortalidadPct(l), l.getPesoPromedioKg(), l.getFechaUltimoPeso(),
                l.enRetiroCarne(hoy) ? l.getRetiroCarneHasta() : null,
                l.enRetiroHuevo(hoy) ? l.getRetiroHuevoHasta() : null);
    }

    private LoteDetalle armarDetalle(Lote l) {
        LocalDate hoy = LocalDate.now(AnimalService.ZONA);
        List<EventoLote> historial =
                eventos.findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(l.getClienteId(), l.getId());
        Set<String> anulados = ProyeccionLote.anulados(historial);
        ProyeccionLote.Estado estado = ProyeccionLote.calcular(historial);

        List<EventoLote> vigentes = historial.stream()
                .filter(e -> e.getTipo() != Tipo.ANULACION && !anulados.contains(e.getId().toString()))
                .toList();
        Especie especie = especies.findById(l.getEspecieId()).orElse(null);
        Raza raza = l.getRazaId() == null ? null : razas.findById(l.getRazaId()).orElse(null);

        List<EventoLoteDto> dtos = historial.stream()
                .map(e -> new EventoLoteDto(e.getId(), e.getFecha(), e.getTipo(), e.getCantidad(), e.getKg(),
                        e.getDatos(), e.getObservacion(), anulados.contains(e.getId().toString()), e.getRegistradoEn()))
                .toList();
        // Los montos son de gestión: solo ADMIN y GERENTE ven lo gastado en el lote.
        boolean gestiona = UsuarioActual.requerido().gestiona();
        var gastos = gestiona ? imputacion.de(l.getClienteId(), Destino.LOTE, l.getId()) : null;
        var economia = gestiona
                ? economia(l, estado, vigentes, imputacion.totalesPorCategoria(l.getClienteId(), Destino.LOTE, l.getId()))
                : null;
        Integer diasIncubacion = Especie.diasIncubacion(l.getEspecieId());
        List<LoteDtos.IncubacionDto> incubaciones = estado.incubaciones().reversed().stream()
                .map(i -> incubacionDto(i, diasIncubacion)).toList();
        return new LoteDetalle(resumen(l, especie, raza, hoy), l.getEdadIngresoDias(),
                indicadores(l, estado, vigentes), dtos, incubaciones, gastos, economia);
    }

    private static LoteDtos.IncubacionDto incubacionDto(ProyeccionLote.Incubacion i, Integer dias) {
        BigDecimal nacimiento = i.nacidos() == null || i.huevos() == 0 ? null : pct(i.nacidos(), i.huevos());
        BigDecimal fertilidad = i.infertiles() == null || i.huevos() == 0 ? null
                : pct(i.huevos() - i.infertiles(), i.huevos());
        return new LoteDtos.IncubacionDto(i.id(), i.fecha(), i.metodo(), i.huevos(), i.comprados(),
                dias == null ? null : i.fecha().atZone(AnimalService.ZONA).toLocalDate().plusDays(dias),
                i.eclosionId(), i.fechaEclosion(), i.nacidos(), i.infertiles(), nacimiento, fertilidad,
                i.loteId(), i.loteCodigo(), i.vendidos());
    }

    private static BigDecimal pct(long parte, long total) {
        return BigDecimal.valueOf(parte * 100.0 / total).setScale(1, RoundingMode.HALF_UP);
    }

    /**
     * Costo y resultado del lote. Las líneas de MEDICAMENTOS imputadas no suman
     * (el medicamento cuenta al aplicarlo desde el botiquín, como en los
     * animales); la compra (COMPRA_ANIMALES) es el costo de entrada. Lo que
     * queda en pie se valora al precio del kilo de las propias ventas del lote.
     */
    static EconomiaLote economia(Lote l, ProyeccionLote.Estado e, List<EventoLote> vigentes,
                                 Map<CategoriaGasto, BigDecimal> imputado) {
        List<String> avisos = new ArrayList<>();
        BigDecimal compra = imputado.getOrDefault(CategoriaGasto.COMPRA_ANIMALES, BigDecimal.ZERO);
        BigDecimal medicamentos = imputado.getOrDefault(CategoriaGasto.MEDICAMENTOS, BigDecimal.ZERO);
        List<RubroLote> rubros = new ArrayList<>();
        BigDecimal gastos = BigDecimal.ZERO;
        for (var r : imputado.entrySet()) {
            if (r.getKey() != CategoriaGasto.COMPRA_ANIMALES && r.getKey() != CategoriaGasto.MEDICAMENTOS) {
                rubros.add(new RubroLote(r.getKey(), r.getKey().etiqueta(), r.getValue()));
                gastos = gastos.add(r.getValue());
            }
        }
        rubros.sort((a, b) -> b.usd().compareTo(a.usd()));

        boolean postura = l.getProposito().ponedor();
        BigDecimal sanidad = BigDecimal.ZERO;
        BigDecimal ventas = BigDecimal.ZERO;
        BigDecimal precioConKg = BigDecimal.ZERO;
        BigDecimal kgConPrecio = BigDecimal.ZERO;
        BigDecimal ventasHuevos = BigDecimal.ZERO;
        long huevosConPrecio = 0;
        int ventasSinPrecio = 0;
        int ventasHuevosSinPrecio = 0;
        for (EventoLote x : vigentes) {
            Object costo = x.getDatos() == null ? null : x.getDatos().get("costoUsd");
            Object precio = x.getDatos() == null ? null : x.getDatos().get("precioUsd");
            if ((x.getTipo() == Tipo.VACUNACION || x.getTipo() == Tipo.TRATAMIENTO) && costo != null) {
                sanidad = sanidad.add(new BigDecimal(costo.toString()));
            } else if (x.getTipo() == Tipo.VENTA) {
                if (precio == null) {
                    ventasSinPrecio++;
                    continue;
                }
                BigDecimal p = new BigDecimal(precio.toString());
                ventas = ventas.add(p);
                if (x.getKg() != null && x.getKg().signum() > 0) {
                    precioConKg = precioConKg.add(p);
                    kgConPrecio = kgConPrecio.add(x.getKg());
                }
            } else if (x.getTipo() == Tipo.VENTA_HUEVOS) {
                if (precio == null) {
                    ventasHuevosSinPrecio++;
                    continue;
                }
                ventasHuevos = ventasHuevos.add(new BigDecimal(precio.toString()));
                huevosConPrecio += x.getCantidad();
            }
        }

        BigDecimal costo = compra.add(gastos).add(sanidad);
        String origen = vigentes.stream().filter(x -> x.getTipo() == Tipo.INGRESO)
                .map(x -> x.dato("origenCodigo")).filter(java.util.Objects::nonNull).findFirst().orElse(null);
        boolean deCamada = vigentes.stream().anyMatch(x ->
                (x.getTipo() == Tipo.INGRESO || x.getTipo() == Tipo.INCORPORACION) && x.dato(DATO_MADRE) != null);
        String reproductoras = vigentes.stream().filter(x -> x.getTipo() == Tipo.INGRESO)
                .map(x -> x.dato("reproductoras")).filter(java.util.Objects::nonNull).findFirst().orElse(null);
        if (origen != null) {
            avisos.add("Viene de la división del lote " + origen + ": lo gastado antes sigue en ese lote");
        } else if (deCamada && compra.signum() == 0) {
            avisos.add("Lechones nacidos en la granja: no tienen compra; lo gastado en las cerdas queda en el hato");
        } else if (reproductoras != null && compra.signum() == 0) {
            avisos.add("Nacidos en la granja (lote " + reproductoras
                    + "): no tienen compra; lo gastado en los reproductores queda en ese lote");
        } else if (compra.signum() == 0) {
            avisos.add("Falta la compra del lote: imputa al lote la factura de los animales (Compra de animales)");
        }
        if (medicamentos.signum() > 0) {
            avisos.add("USD " + medicamentos.setScale(2, RoundingMode.HALF_UP).toPlainString()
                    + " de medicamentos imputados no suman: el medicamento cuenta al aplicarlo desde el botiquín");
        }
        if (ventasSinPrecio > 0) {
            avisos.add(ventasSinPrecio == 1 ? "Una venta no tiene precio" : ventasSinPrecio + " ventas no tienen precio");
        }
        if (ventasHuevosSinPrecio > 0) {
            avisos.add(ventasHuevosSinPrecio == 1 ? "Una venta de huevos no tiene precio"
                    : ventasHuevosSinPrecio + " ventas de huevos no tienen precio");
        }

        BigDecimal precioKg = kgConPrecio.signum() > 0 ? precioConKg.divide(kgConPrecio, 2, RoundingMode.HALF_UP) : null;
        BigDecimal kgEnPie = e.actual() > 0 && e.pesoPromedioKg() != null
                ? e.pesoPromedioKg().multiply(BigDecimal.valueOf(e.actual())) : null;
        BigDecimal valorEnPie;
        boolean avesSinValor = false; // postura: el resultado sale sin las aves que quedan
        if (e.actual() == 0) {
            valorEnPie = BigDecimal.ZERO;
        } else if (kgEnPie != null && precioKg != null) {
            valorEnPie = kgEnPie.multiply(precioKg).setScale(2, RoundingMode.HALF_UP);
        } else {
            valorEnPie = null;
            if (postura) {
                avesSinValor = true;
                avisos.add("El resultado no cuenta lo que valen las aves que quedan (falta "
                        + (kgEnPie == null ? "una pesada" : "una venta de aves con precio y kg") + ")");
            } else if (kgEnPie == null) {
                avisos.add("Registra una pesada para valorar los animales que quedan");
            } else {
                avisos.add("Sin una venta con precio y kg no hay precio del kilo para valorar los animales que quedan");
            }
        }

        // Los separados a otro lote salieron como "vendidos" a ese lote, al precio del kilo de este.
        if (e.separados() > 0) {
            if (precioKg != null && e.kgSeparados().signum() > 0) {
                if (valorEnPie != null) {
                    valorEnPie = valorEnPie.add(e.kgSeparados().multiply(precioKg).setScale(2, RoundingMode.HALF_UP));
                }
            } else {
                avisos.add("No se valoran los " + e.separados() + " animales que pasaron a otro lote (falta "
                        + (e.kgSeparados().signum() == 0 ? "una pesada" : "una venta con precio y kg") + ")");
                if (!postura) { // en postura cuentan 0, como las aves que quedan
                    valorEnPie = null;
                }
            }
        }

        BigDecimal kgProducidos = e.kgVendidos().add(e.kgSeparados()).add(kgEnPie == null ? BigDecimal.ZERO : kgEnPie);
        BigDecimal costoKg = kgProducidos.signum() > 0 && costo.signum() > 0
                ? costo.divide(kgProducidos, 2, RoundingMode.HALF_UP) : null;
        BigDecimal porAnimal = e.inicial() > 0
                ? costo.divide(BigDecimal.valueOf(e.inicial()), 2, RoundingMode.HALF_UP) : null;
        BigDecimal ingresos = ventas.add(ventasHuevos);
        BigDecimal resultado = valorEnPie != null ? ingresos.add(valorEnPie).subtract(costo)
                : avesSinValor ? ingresos.subtract(costo) : null;
        BigDecimal costoHuevo = postura && e.huevos() > 0 && costo.signum() > 0
                ? costo.divide(BigDecimal.valueOf(e.huevos()), 4, RoundingMode.HALF_UP) : null;
        BigDecimal precioHuevo = huevosConPrecio > 0
                ? ventasHuevos.divide(BigDecimal.valueOf(huevosConPrecio), 4, RoundingMode.HALF_UP) : null;

        return new EconomiaLote(escala(compra), escala(gastos), rubros, escala(sanidad), escala(costo), porAnimal,
                costoKg, escala(ventas), escala(ventasHuevos), costoHuevo, precioHuevo, precioKg, valorEnPie,
                resultado == null ? null : escala(resultado), avisos);
    }

    private static BigDecimal escala(BigDecimal v) {
        return v.setScale(2, RoundingMode.HALF_UP);
    }

    /**
     * @param vigentes eventos no anulados, del más reciente al más antiguo
     */
    static Indicadores indicadores(Lote l, ProyeccionLote.Estado e, List<EventoLote> vigentes) {
        // Conversión: alimento ÷ carne producida (lo que pesa hoy + lo vendido − lo que pesaba al entrar).
        BigDecimal conversion = null;
        if (!l.getProposito().ponedor() && e.pesoPromedioKg() != null && e.pesoIngresoKg() != null
                && e.alimentoKg().signum() > 0) {
            BigDecimal producido = e.pesoPromedioKg().multiply(BigDecimal.valueOf(e.actual()))
                    .add(e.kgVendidos())
                    .add(e.kgSeparados())
                    .subtract(e.pesoIngresoKg().multiply(BigDecimal.valueOf(e.inicial())));
            if (producido.signum() > 0) {
                conversion = e.alimentoKg().divide(producido, 2, RoundingMode.HALF_UP);
            }
        }

        // Ganancia diaria: entre las dos últimas pesadas (el ingreso con peso cuenta como la primera).
        List<EventoLote> pesos = vigentes.stream()
                .filter(x -> x.getKg() != null && (x.getTipo() == Tipo.PESADA || x.getTipo() == Tipo.INGRESO))
                .limit(2).toList();
        BigDecimal gdp = null;
        if (pesos.size() == 2) {
            double dias = Duration.between(pesos.get(1).getFecha(), pesos.get(0).getFecha()).toSeconds() / 86_400.0;
            if (dias >= 1) {
                gdp = pesos.get(0).getKg().subtract(pesos.get(1).getKg()).multiply(BigDecimal.valueOf(1000))
                        .divide(BigDecimal.valueOf(Math.round(dias)), 1, RoundingMode.HALF_UP);
            }
        }

        // Ventana de 7 días (hasta hoy o hasta el cierre) para postura y consumo.
        Instant fin = l.getFechaCierre() != null ? l.getFechaCierre() : Instant.now();
        Instant desde = fin.minus(Duration.ofDays(7));
        Instant inicioVentana = desde.isBefore(l.getFechaIngreso()) ? l.getFechaIngreso() : desde;
        long diasVentana = Math.max(1, Math.round(Duration.between(inicioVentana, fin).toSeconds() / 86_400.0));
        long huevos7 = 0;
        BigDecimal alimento7 = BigDecimal.ZERO;
        for (EventoLote x : vigentes) {
            if (x.getFecha().isBefore(desde)) {
                break;
            }
            if (x.getTipo() == Tipo.PRODUCCION_HUEVOS) {
                huevos7 += x.getCantidad();
            } else if (x.getTipo() == Tipo.ALIMENTO) {
                alimento7 = alimento7.add(x.getKg());
            }
        }
        int animales = e.actual();
        boolean ponedor = l.getProposito().ponedor();
        boolean conGallos = l.getProposito().conGallos();
        // La postura se mide sobre las hembras (los gallos no ponen).
        int hembras = conGallos ? Math.max(0, animales - e.machos()) : animales;
        BigDecimal postura = null;
        if (ponedor && hembras > 0 && huevos7 > 0) {
            postura = BigDecimal.valueOf(huevos7 * 100.0 / (hembras * (double) diasVentana))
                    .setScale(1, RoundingMode.HALF_UP);
        }
        long puestos = 0, nacidos = 0;
        for (var i : e.incubaciones()) {
            if (i.nacidos() != null) {
                puestos += i.huevos();
                nacidos += i.nacidos();
            }
        }
        BigDecimal consumo = animales > 0 && alimento7.signum() > 0
                ? alimento7.multiply(BigDecimal.valueOf(1000))
                        .divide(BigDecimal.valueOf(animales * diasVentana), 1, RoundingMode.HALF_UP)
                : null;

        return new Indicadores(mortalidadPct(l), conversion, gdp, postura, e.huevos(),
                ponedor ? huevos7 : null, e.alimentoKg(), consumo,
                e.descartes(), e.vendidos(), e.kgVendidos(), e.huevosVendidos(), e.huevosEnExistencia(),
                e.huevosEnRetiro(), e.separados(), conGallos ? e.machos() : null, conGallos ? hembras : null,
                e.huevosIncubables(), puestos > 0 ? pct(nacidos, puestos) : null);
    }
}
