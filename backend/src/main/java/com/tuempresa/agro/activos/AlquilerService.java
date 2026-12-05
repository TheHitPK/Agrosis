package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.activos.ActivosDtos.AlquilerDetalle;
import com.tuempresa.agro.activos.ActivosDtos.AlquilerDto;
import com.tuempresa.agro.activos.ActivosDtos.AlquilerRequest;
import com.tuempresa.agro.activos.ActivosDtos.EstadoAlquiler;
import com.tuempresa.agro.activos.ActivosDtos.MovimientoDto;
import com.tuempresa.agro.activos.ActivosDtos.MovimientoRequest;
import com.tuempresa.agro.activos.ActivosDtos.PanelAlquileres;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.finanzas.Contacto;
import com.tuempresa.agro.finanzas.ContactoRepository;
import com.tuempresa.agro.recursos.Potrero;
import com.tuempresa.agro.recursos.PotreroRepository;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Alquileres tomados y dados. Lo devengado se calcula al leer: por DIA o MES
 * según los días o meses iniciados desde el inicio (× cantidad), FIJO una vez,
 * y HORA o HECTAREA según los cargos registrados. Saldo = devengado − pagos.
 */
@Service
public class AlquilerService {

    static final ZoneId ZONA = ZoneId.of("America/Caracas");

    private final AccesoEstablecimiento acceso;
    private final AlquilerRepository alquileres;
    private final MovimientoAlquilerRepository movimientos;
    private final ActivoRepository activos;
    private final PotreroRepository potreros;
    private final ContactoRepository contactos;
    private final EntityManager em;

    public AlquilerService(AccesoEstablecimiento acceso, AlquilerRepository alquileres,
                           MovimientoAlquilerRepository movimientos, ActivoRepository activos,
                           PotreroRepository potreros, ContactoRepository contactos, EntityManager em) {
        this.acceso = acceso;
        this.alquileres = alquileres;
        this.movimientos = movimientos;
        this.activos = activos;
        this.potreros = potreros;
        this.contactos = contactos;
        this.em = em;
    }

    // ------------------------------------------------------------------ consultas

    @Transactional(readOnly = true)
    public PanelAlquileres panel(UUID establecimientoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        LocalDate hoy = LocalDate.now(ZONA);
        List<AlquilerDto> lista = armar(u.clienteId(),
                alquileres.findByClienteIdAndEstablecimientoIdOrderByInicioDesc(u.clienteId(), establecimientoId), hoy)
                .stream().sorted(Comparator.comparing(AlquilerDto::estado)
                        .thenComparing(AlquilerDto::inicio, Comparator.reverseOrder())).toList();
        BigDecimal porCobrar = BigDecimal.ZERO;
        BigDecimal porPagar = BigDecimal.ZERO;
        for (AlquilerDto a : lista) {
            if (a.estado() == EstadoAlquiler.ANULADO || a.saldoUsd().signum() <= 0) {
                continue;
            }
            if (a.sentido() == Alquiler.Sentido.DADO) {
                porCobrar = porCobrar.add(a.saldoUsd());
            } else {
                porPagar = porPagar.add(a.saldoUsd());
            }
        }
        return new PanelAlquileres(lista, porCobrar, porPagar);
    }

    @Transactional(readOnly = true)
    public AlquilerDetalle detalle(UUID alquilerId) {
        UsuarioActual u = UsuarioActual.requerido();
        Alquiler a = cargar(alquilerId, u);
        acceso.verificarLectura(a.getEstablecimientoId());
        return armarDetalle(u.clienteId(), a);
    }

    /** Alquileres en los que se dio este activo (para su ficha). */
    @Transactional(readOnly = true)
    public List<AlquilerDto> deActivo(UUID cliente, Activo activo) {
        List<Alquiler> lista = alquileres.findByClienteIdAndEstablecimientoIdOrderByInicioDesc(cliente,
                activo.getEstablecimientoId()).stream().filter(a -> activo.getId().equals(a.getActivoId())).toList();
        return armar(cliente, lista, LocalDate.now(ZONA));
    }

    /** Activos dados en alquiler hoy: activoId → alquiler. */
    @Transactional(readOnly = true)
    public Map<UUID, Alquiler> activosAlquiladosHoy(UUID cliente, UUID establecimientoId) {
        LocalDate hoy = LocalDate.now(ZONA);
        return alquileres.findByClienteIdAndEstablecimientoIdOrderByInicioDesc(cliente, establecimientoId).stream()
                .filter(a -> a.getActivoId() != null && estado(a, hoy) == EstadoAlquiler.VIGENTE)
                .collect(Collectors.toMap(Alquiler::getActivoId, a -> a, (x, y) -> x));
    }

    /** Nombre de la contraparte de un alquiler. */
    @Transactional(readOnly = true)
    public String contraparte(Alquiler a) {
        return contactos.findById(a.getContactoId()).map(Contacto::getNombre).orElse("—");
    }

    // ------------------------------------------------------------------ escritura

    @Transactional
    public AlquilerDetalle crear(UUID establecimientoId, AlquilerRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        UUID cliente = u.clienteId();
        if (r.id() != null) {
            var previo = alquileres.findByIdAndClienteId(r.id(), cliente);
            if (previo.isPresent()) {
                return armarDetalle(cliente, previo.get()); // reintento
            }
        }
        if (r.fin() != null && r.fin().isBefore(r.inicio())) {
            throw invalido("El fin no puede ser anterior al inicio");
        }
        contactos.findByIdAndClienteId(r.contactoId(), cliente)
                .orElseThrow(() -> invalido("La contraparte no existe: agrégala en los contactos"));
        boolean porTrabajo = r.modalidad() == Alquiler.Modalidad.HORA || r.modalidad() == Alquiler.Modalidad.HECTAREA;
        BigDecimal cantidad = porTrabajo || r.cantidad() == null ? BigDecimal.ONE : r.cantidad();

        if (r.activoId() != null) {
            if (r.sentido() != Alquiler.Sentido.DADO) {
                throw invalido("Solo se indica el activo cuando la finca lo da en alquiler");
            }
            Activo act = activos.findByIdAndClienteId(r.activoId(), cliente)
                    .filter(x -> x.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> invalido("El activo no es de esta finca"));
            if (!act.isActivo()) {
                throw conflicto(act.getNombre() + " está dado de baja");
            }
        }
        if (r.potreroId() != null) {
            if (r.sentido() != Alquiler.Sentido.DADO) {
                throw invalido("Solo se indica el potrero cuando la finca lo da en alquiler o a pastaje");
            }
            potreros.findByIdAndClienteId(r.potreroId(), cliente)
                    .filter(p -> p.getEstablecimientoId().equals(establecimientoId))
                    .orElseThrow(() -> invalido("El potrero no es de esta finca"));
        }
        Alquiler a = new Alquiler(r.id() != null ? r.id() : UUID.randomUUID(), cliente, establecimientoId, r.sentido(),
                r.objeto(), r.activoId(), r.potreroId(), r.contactoId(), r.descripcion().trim(), r.modalidad(),
                r.tarifaUsd().setScale(2, RoundingMode.HALF_UP), cantidad, r.inicio(), r.fin(),
                vacioANull(r.observacion()), u.id());
        verificarSinSolape(a, a.getInicio(), a.getFin());
        em.persist(a);
        return armarDetalle(cliente, a);
    }

    @Transactional
    public AlquilerDetalle terminar(UUID alquilerId, LocalDate fin) {
        UsuarioActual u = UsuarioActual.requerido();
        Alquiler a = cargar(alquilerId, u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (a.isAnulado()) {
            throw conflicto("El alquiler está anulado");
        }
        if (fin.isBefore(a.getInicio())) {
            throw invalido("El fin no puede ser anterior al inicio (" + a.getInicio() + ")");
        }
        verificarSinSolape(a, a.getInicio(), fin);
        a.terminar(fin);
        return armarDetalle(u.clienteId(), a);
    }

    @Transactional
    public AlquilerDetalle anular(UUID alquilerId, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        Alquiler a = cargar(alquilerId, u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (!a.isAnulado()) {
            a.anular(vacioANull(motivo));
        }
        return armarDetalle(u.clienteId(), a);
    }

    @Transactional
    public AlquilerDetalle registrarMovimiento(UUID alquilerId, MovimientoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        Alquiler a = cargar(alquilerId, u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (movimientos.findByIdAndClienteId(r.id(), u.clienteId()).isPresent()) {
            return armarDetalle(u.clienteId(), a); // reintento
        }
        if (a.isAnulado()) {
            throw conflicto("El alquiler está anulado");
        }
        LocalDate fecha = r.fecha() != null ? r.fecha() : LocalDate.now(ZONA);
        if (fecha.isAfter(LocalDate.now(ZONA))) {
            throw invalido("La fecha no puede ser futura");
        }
        BigDecimal monto = r.montoUsd();
        BigDecimal cantidad = null;
        if (r.tipo() == MovimientoAlquiler.Tipo.CARGO && r.cantidad() != null) {
            if (a.getModalidad() != Alquiler.Modalidad.HORA && a.getModalidad() != Alquiler.Modalidad.HECTAREA) {
                throw invalido("Las horas o hectáreas solo se cargan en alquileres por hora o por hectárea");
            }
            cantidad = r.cantidad();
            if (monto == null) {
                monto = cantidad.multiply(a.getTarifaUsd());
            }
        }
        if (monto == null || monto.signum() <= 0) {
            throw invalido(r.tipo() == MovimientoAlquiler.Tipo.PAGO ? "Indica el monto del pago"
                    : "Indica las horas/hectáreas trabajadas o el monto del cargo");
        }
        em.persist(new MovimientoAlquiler(r.id(), u.clienteId(), a.getId(), fecha, r.tipo(), cantidad,
                monto.setScale(2, RoundingMode.HALF_UP), vacioANull(r.referencia()), vacioANull(r.observacion()),
                u.id()));
        em.flush();
        return armarDetalle(u.clienteId(), a);
    }

    @Transactional
    public AlquilerDetalle anularMovimiento(UUID movimientoId, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        MovimientoAlquiler m = movimientos.findByIdAndClienteId(movimientoId, u.clienteId())
                .orElseThrow(() -> noEncontrado("Movimiento"));
        Alquiler a = cargar(m.getAlquilerId(), u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (!m.isAnulado()) {
            m.anular(vacioANull(motivo));
            em.flush();
        }
        return armarDetalle(u.clienteId(), a);
    }

    // ------------------------------------------------------------------ cálculo

    /** Un activo o un potrero entero no se dan a dos alquileres a la vez (el pastaje sí comparte potrero). */
    private void verificarSinSolape(Alquiler nuevo, LocalDate inicio, LocalDate fin) {
        boolean porActivo = nuevo.getActivoId() != null;
        boolean porPotrero = nuevo.getPotreroId() != null && nuevo.getObjeto() != Alquiler.Objeto.PASTAJE;
        if (!porActivo && !porPotrero) {
            return;
        }
        for (Alquiler otro : alquileres.findByClienteIdAndEstablecimientoIdOrderByInicioDesc(nuevo.getClienteId(),
                nuevo.getEstablecimientoId())) {
            if (otro.getId().equals(nuevo.getId()) || otro.isAnulado() || otro.getSentido() != Alquiler.Sentido.DADO) {
                continue;
            }
            boolean mismo = porActivo ? nuevo.getActivoId().equals(otro.getActivoId())
                    : nuevo.getPotreroId().equals(otro.getPotreroId()) && otro.getObjeto() != Alquiler.Objeto.PASTAJE;
            boolean solapa = (fin == null || !fin.isBefore(otro.getInicio()))
                    && (otro.getFin() == null || !otro.getFin().isBefore(inicio));
            if (mismo && solapa) {
                throw conflicto("Ya está alquilado a " + contraparte(otro) + " desde el " + otro.getInicio()
                        + (otro.getFin() != null ? " hasta el " + otro.getFin() : " sin fecha de fin"));
            }
        }
    }

    static EstadoAlquiler estado(Alquiler a, LocalDate hoy) {
        if (a.isAnulado()) {
            return EstadoAlquiler.ANULADO;
        }
        if (hoy.isBefore(a.getInicio())) {
            return EstadoAlquiler.PROGRAMADO;
        }
        if (a.getFin() != null && a.getFin().isBefore(hoy)) {
            return EstadoAlquiler.TERMINADO;
        }
        return EstadoAlquiler.VIGENTE;
    }

    /** Días o meses iniciados entre el inicio y hoy (o el fin, si ya pasó). Solo DIA y MES. */
    static Integer periodos(Alquiler a, LocalDate hoy) {
        if (a.getModalidad() != Alquiler.Modalidad.DIA && a.getModalidad() != Alquiler.Modalidad.MES) {
            return null;
        }
        LocalDate hasta = a.getFin() != null && a.getFin().isBefore(hoy) ? a.getFin() : hoy;
        if (hasta.isBefore(a.getInicio())) {
            return 0;
        }
        long n = a.getModalidad() == Alquiler.Modalidad.DIA
                ? ChronoUnit.DAYS.between(a.getInicio(), hasta) + 1
                : ChronoUnit.MONTHS.between(a.getInicio(), hasta) + 1;
        return (int) n;
    }

    private List<AlquilerDto> armar(UUID cliente, List<Alquiler> lista, LocalDate hoy) {
        if (lista.isEmpty()) {
            return List.of();
        }
        Map<UUID, List<MovimientoAlquiler>> movs = movimientos
                .vigentesDe(cliente, lista.stream().map(Alquiler::getId).toList()).stream()
                .collect(Collectors.groupingBy(MovimientoAlquiler::getAlquilerId));
        Set<UUID> idsContacto = lista.stream().map(Alquiler::getContactoId).collect(Collectors.toSet());
        Map<UUID, String> nombres = new HashMap<>();
        contactos.findAllById(idsContacto).forEach(c -> nombres.put(c.getId(), c.getNombre()));
        Set<UUID> idsActivo = new HashSet<>();
        Set<UUID> idsPotrero = new HashSet<>();
        lista.forEach(a -> {
            if (a.getActivoId() != null) {
                idsActivo.add(a.getActivoId());
            }
            if (a.getPotreroId() != null) {
                idsPotrero.add(a.getPotreroId());
            }
        });
        Map<UUID, String> bienes = new HashMap<>();
        activos.findAllById(idsActivo).forEach(x -> bienes.put(x.getId(), x.getNombre()));
        potreros.findAllById(idsPotrero).forEach((Potrero p) -> bienes.put(p.getId(), p.getNombre()));

        return lista.stream().map(a -> {
            List<MovimientoAlquiler> m = movs.getOrDefault(a.getId(), List.of());
            BigDecimal cargos = suma(m, MovimientoAlquiler.Tipo.CARGO);
            BigDecimal pagado = suma(m, MovimientoAlquiler.Tipo.PAGO);
            Integer periodos = periodos(a, hoy);
            BigDecimal base = switch (a.getModalidad()) {
                case DIA, MES -> a.getTarifaUsd().multiply(a.getCantidad()).multiply(BigDecimal.valueOf(periodos));
                case FIJO -> hoy.isBefore(a.getInicio()) ? BigDecimal.ZERO : a.getTarifaUsd().multiply(a.getCantidad());
                case HORA, HECTAREA -> BigDecimal.ZERO;
            };
            BigDecimal devengado = base.add(cargos).setScale(2, RoundingMode.HALF_UP);
            String bien = a.getActivoId() != null ? bienes.get(a.getActivoId())
                    : a.getPotreroId() != null ? bienes.get(a.getPotreroId()) : null;
            return new AlquilerDto(a.getId(), a.getSentido(), a.getObjeto(), a.getActivoId(), a.getPotreroId(), bien,
                    a.getContactoId(), nombres.getOrDefault(a.getContactoId(), "—"), a.getDescripcion(),
                    a.getModalidad(), a.getTarifaUsd(), a.getCantidad(), a.getInicio(), a.getFin(), a.getObservacion(),
                    estado(a, hoy), a.getMotivoAnulacion(), periodos, devengado, pagado,
                    devengado.subtract(pagado));
        }).toList();
    }

    private static BigDecimal suma(List<MovimientoAlquiler> m, MovimientoAlquiler.Tipo tipo) {
        return m.stream().filter(x -> x.getTipo() == tipo).map(MovimientoAlquiler::getMontoUsd)
                .reduce(BigDecimal.ZERO, BigDecimal::add).setScale(2, RoundingMode.HALF_UP);
    }

    private AlquilerDetalle armarDetalle(UUID cliente, Alquiler a) {
        List<MovimientoDto> movs = movimientos.findByClienteIdAndAlquilerIdOrderByFechaDescRegistradoEnDesc(cliente,
                a.getId()).stream().map(m -> new MovimientoDto(m.getId(), m.getTipo(), m.getFecha(), m.getCantidad(),
                m.getMontoUsd(), m.getReferencia(), m.getObservacion(), m.isAnulado(), m.getMotivoAnulacion())).toList();
        return new AlquilerDetalle(armar(cliente, List.of(a), LocalDate.now(ZONA)).getFirst(), movs);
    }

    private Alquiler cargar(UUID id, UsuarioActual u) {
        return alquileres.findByIdAndClienteId(id, u.clienteId()).orElseThrow(() -> noEncontrado("Alquiler"));
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }

    static ResponseStatusException conflicto(String mensaje) {
        return new ResponseStatusException(HttpStatus.CONFLICT, mensaje);
    }

    static ResponseStatusException noEncontrado(String que) {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, que + " no encontrado");
    }
}
