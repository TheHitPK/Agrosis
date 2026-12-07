package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.tuempresa.agro.activos.ActivosDtos.ActivoDetalle;
import com.tuempresa.agro.activos.ActivosDtos.ActivoDto;
import com.tuempresa.agro.activos.ActivosDtos.ActivoRequest;
import com.tuempresa.agro.activos.ActivosDtos.AlquilerDto;
import com.tuempresa.agro.activos.ActivosDtos.EstadoActivo;
import com.tuempresa.agro.activos.ActivosDtos.EstadoServicio;
import com.tuempresa.agro.activos.ActivosDtos.PanelActivos;
import com.tuempresa.agro.activos.ActivosDtos.RegistroDto;
import com.tuempresa.agro.activos.ActivosDtos.RegistroRequest;
import com.tuempresa.agro.activos.ActivosDtos.TrasladoActivoRequest;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.establecimiento.Establecimiento;
import com.tuempresa.agro.finanzas.Destino;
import com.tuempresa.agro.finanzas.ImputacionGastos;
import com.tuempresa.agro.recursos.RecursosService;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Maquinaria y equipos con su bitácora. Estado, lectura actual, próximo
 * servicio y consumo se calculan al leer desde los registros no anulados.
 */
@Service
public class ActivoService {

    private static final Duration TOLERANCIA_FUTURO = Duration.ofMinutes(10);
    private static final BigDecimal AVISO_SERVICIO = new BigDecimal("0.10"); // PRONTO: falta ≤ 10 % del intervalo
    private static final int AVISO_DIAS = 7;

    private final AccesoEstablecimiento acceso;
    private final ActivoRepository activos;
    private final RegistroActivoRepository registros;
    private final AlquilerService alquileres;
    private final ImputacionGastos imputacion;
    private final EntityManager em;

    public ActivoService(AccesoEstablecimiento acceso, ActivoRepository activos, RegistroActivoRepository registros,
                         AlquilerService alquileres, ImputacionGastos imputacion, EntityManager em) {
        this.acceso = acceso;
        this.activos = activos;
        this.registros = registros;
        this.alquileres = alquileres;
        this.imputacion = imputacion;
        this.em = em;
    }

    // ------------------------------------------------------------------ consultas

    @Transactional(readOnly = true)
    public PanelActivos panel(UUID establecimientoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        return armarPanel(u.clienteId(), establecimientoId);
    }

    @Transactional(readOnly = true)
    public ActivoDetalle detalle(UUID activoId) {
        UsuarioActual u = UsuarioActual.requerido();
        Activo a = cargar(activoId, u);
        acceso.verificarLectura(a.getEstablecimientoId());
        return armarDetalle(u, a);
    }

    // ------------------------------------------------------------------ escritura

    @Transactional
    public PanelActivos crear(UUID establecimientoId, ActivoRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (r.id() != null && activos.findByIdAndClienteId(r.id(), u.clienteId()).isPresent()) {
            return armarPanel(u.clienteId(), establecimientoId); // reintento
        }
        Activo a = new Activo(r.id() != null ? r.id() : UUID.randomUUID(), u.clienteId(), establecimientoId);
        aplicar(a, r);
        em.persist(a);
        em.flush();
        return armarPanel(u.clienteId(), establecimientoId);
    }

    @Transactional
    public ActivoDetalle editar(UUID activoId, ActivoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        Activo a = cargar(activoId, u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        aplicar(a, r);
        if (r.activo() != null && r.activo() != a.isActivo()) {
            if (!r.activo() && alquileres.activosAlquiladosHoy(u.clienteId(), a.getEstablecimientoId())
                    .containsKey(a.getId())) {
                throw AlquilerService.conflicto("No se puede dar de baja: está alquilado. Termina primero el alquiler");
            }
            a.setActivo(r.activo());
        }
        em.flush();
        return armarDetalle(u, a);
    }

    private void aplicar(Activo a, ActivoRequest r) {
        String nombre = r.nombre().trim();
        if (activos.existeNombre(a.getEstablecimientoId(), nombre, a.getId())) {
            throw AlquilerService.conflicto("Ya existe " + nombre + " en esta finca");
        }
        Activo.Medidor medidor = r.medidor() != null ? r.medidor() : Activo.Medidor.NINGUNO;
        BigDecimal lecturaInicial = medidor == Activo.Medidor.NINGUNO || r.lecturaInicial() == null
                ? BigDecimal.ZERO : r.lecturaInicial().setScale(1, RoundingMode.HALF_UP);
        BigDecimal servicioCada = medidor == Activo.Medidor.NINGUNO || r.servicioCada() == null
                ? null : r.servicioCada().setScale(1, RoundingMode.HALF_UP);
        a.actualizar(nombre, r.tipo(), vacioANull(r.marca()), vacioANull(r.modelo()), vacioANull(r.serial()),
                r.anio() == null ? null : r.anio().shortValue(), r.fechaAdquisicion(),
                r.valorUsd() == null ? null : r.valorUsd().setScale(2, RoundingMode.HALF_UP), medidor, lecturaInicial,
                servicioCada, r.servicioCadaDias() == null ? null : r.servicioCadaDias().shortValue(),
                vacioANull(r.observacion()), r.vidaUtilAnios() == null ? null : r.vidaUtilAnios().shortValue(),
                r.valorResidualUsd() == null ? null : r.valorResidualUsd().setScale(2, RoundingMode.HALF_UP));
        if (r.valorResidualUsd() != null && r.valorUsd() != null && r.valorResidualUsd().compareTo(r.valorUsd()) > 0) {
            throw AlquilerService.invalido("El valor residual no puede ser mayor que el valor del activo");
        }
    }

    /**
     * Traslado a otra finca propia: escritura en las dos, activo de alta, no
     * alquilado hoy (el alquiler es de la finca de origen) y nombre libre en el
     * destino. Queda un registro TRASLADO en la bitácora; para deshacerlo se
     * traslada de vuelta.
     */
    @Transactional
    public ActivoDetalle trasladar(UUID activoId, TrasladoActivoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        Activo a = cargar(activoId, u);
        UUID origen = a.getEstablecimientoId();
        acceso.verificarEscritura(origen);
        if (r.establecimientoId().equals(origen)) {
            throw AlquilerService.invalido("El activo ya está en esa finca");
        }
        acceso.verificarEscritura(r.establecimientoId());
        if (!a.isActivo()) {
            throw AlquilerService.conflicto(a.getNombre() + " está dado de baja");
        }
        if (alquileres.activosAlquiladosHoy(u.clienteId(), origen).containsKey(a.getId())) {
            throw AlquilerService.conflicto("Está alquilado: termina primero el alquiler");
        }
        if (activos.existeNombre(r.establecimientoId(), a.getNombre(), a.getId())) {
            throw AlquilerService.conflicto("Ya existe " + a.getNombre() + " en la finca de destino");
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        if (fecha.isAfter(Instant.now().plus(TOLERANCIA_FUTURO))) {
            throw AlquilerService.invalido("La fecha no puede ser futura");
        }
        String de = em.find(Establecimiento.class, origen).getNombre();
        String a2 = em.find(Establecimiento.class, r.establecimientoId()).getNombre();
        em.persist(new RegistroActivo(UUID.randomUUID(), u.clienteId(), a.getId(), fecha, RegistroActivo.Tipo.TRASLADO,
                null, null, "De " + de + " a " + a2, u.id()));
        a.trasladar(r.establecimientoId());
        em.flush();
        return armarDetalle(u, a);
    }

    /** Registra uso, combustible, mantenimiento, falla o reparación. Idempotente por id. */
    @Transactional
    public ActivoDetalle registrar(UUID activoId, RegistroRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        Activo a = cargar(activoId, u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (registros.findByIdAndClienteId(r.id(), u.clienteId()).isPresent()) {
            return armarDetalle(u, a);
        }
        if (!a.isActivo()) {
            throw AlquilerService.conflicto(a.getNombre() + " está dado de baja");
        }
        if (r.tipo() == RegistroActivo.Tipo.TRASLADO) {
            throw AlquilerService.invalido("El traslado se hace con \"Trasladar a otra finca\"");
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        if (fecha.isAfter(Instant.now().plus(TOLERANCIA_FUTURO))) {
            throw AlquilerService.invalido("La fecha no puede ser futura");
        }
        boolean combustible = r.tipo() == RegistroActivo.Tipo.COMBUSTIBLE;
        if (combustible && r.litros() == null) {
            throw AlquilerService.invalido("Indica los litros cargados");
        }
        BigDecimal lectura = a.getMedidor() == Activo.Medidor.NINGUNO || r.lectura() == null
                ? null : r.lectura().setScale(1, RoundingMode.HALF_UP);
        if (lectura != null) {
            verificarLectura(a, fecha, lectura);
        }
        em.persist(new RegistroActivo(r.id(), u.clienteId(), a.getId(), fecha, r.tipo(), lectura,
                combustible ? r.litros().setScale(1, RoundingMode.HALF_UP) : null, vacioANull(r.descripcion()), u.id()));
        em.flush();
        return armarDetalle(u, a);
    }

    /** El horómetro no retrocede: la lectura queda entre la anterior y la siguiente en fecha. */
    private void verificarLectura(Activo a, Instant fecha, BigDecimal lectura) {
        String unidad = unidad(a.getMedidor());
        if (lectura.compareTo(a.getLecturaInicial()) < 0) {
            throw AlquilerService.conflicto("La lectura (" + texto(lectura) + " " + unidad
                    + ") es menor que la inicial (" + texto(a.getLecturaInicial()) + ")");
        }
        for (RegistroActivo x : registros.findByClienteIdAndActivoIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(),
                a.getId())) {
            if (x.isAnulado() || x.getLectura() == null) {
                continue;
            }
            if (!x.getFecha().isAfter(fecha) && lectura.compareTo(x.getLectura()) < 0) {
                throw AlquilerService.conflicto("La lectura (" + texto(lectura) + " " + unidad
                        + ") es menor que la anterior (" + texto(x.getLectura()) + ")");
            }
            if (x.getFecha().isAfter(fecha) && lectura.compareTo(x.getLectura()) > 0) {
                throw AlquilerService.conflicto("La lectura (" + texto(lectura) + " " + unidad
                        + ") es mayor que una posterior (" + texto(x.getLectura()) + ")");
            }
        }
    }

    @Transactional
    public ActivoDetalle anular(UUID registroId, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        RegistroActivo reg = registros.findByIdAndClienteId(registroId, u.clienteId())
                .orElseThrow(() -> AlquilerService.noEncontrado("Registro"));
        Activo a = cargar(reg.getActivoId(), u);
        acceso.verificarEscritura(a.getEstablecimientoId());
        if (reg.getTipo() == RegistroActivo.Tipo.TRASLADO) {
            throw AlquilerService.conflicto("Un traslado no se anula: traslada el activo de vuelta");
        }
        if (!reg.isAnulado()) {
            reg.anular(vacioANull(motivo));
            em.flush();
        }
        return armarDetalle(u, a);
    }

    // ------------------------------------------------------------------ armado

    private PanelActivos armarPanel(UUID cliente, UUID est) {
        List<Activo> lista = activos.findByClienteIdAndEstablecimientoId(cliente, est);
        Map<UUID, List<RegistroActivo>> porActivo = lista.isEmpty() ? Map.of()
                : registros.deActivos(cliente, lista.stream().map(Activo::getId).toList()).stream()
                .collect(Collectors.groupingBy(RegistroActivo::getActivoId));
        Map<UUID, Alquiler> alquilados = alquileres.activosAlquiladosHoy(cliente, est);
        LocalDate hoy = LocalDate.now(AlquilerService.ZONA);
        List<ActivoDto> dtos = lista.stream()
                .map(a -> calcular(a, porActivo.getOrDefault(a.getId(), List.of()), hoy, alquilados.get(a.getId())))
                .sorted(Comparator.comparing((ActivoDto d) -> !d.activo())
                        .thenComparing(ActivoDto::nombre, RecursosService::compararNatural))
                .toList();
        int reparacion = 0;
        int vencido = 0;
        int pronto = 0;
        for (ActivoDto d : dtos) {
            if (!d.activo()) {
                continue;
            }
            if (d.estado() == EstadoActivo.EN_REPARACION) {
                reparacion++;
            }
            if (d.servicio() == EstadoServicio.VENCIDO) {
                vencido++;
            } else if (d.servicio() == EstadoServicio.PRONTO) {
                pronto++;
            }
        }
        return new PanelActivos(dtos, reparacion, vencido, pronto);
    }

    private ActivoDetalle armarDetalle(UsuarioActual u, Activo a) {
        List<RegistroActivo> regs = registros.findByClienteIdAndActivoIdOrderByFechaDescRegistradoEnDesc(u.clienteId(),
                a.getId());
        Alquiler alquilado = alquileres.activosAlquiladosHoy(u.clienteId(), a.getEstablecimientoId()).get(a.getId());
        ActivoDto dto = calcular(a, regs, LocalDate.now(AlquilerService.ZONA), alquilado);
        List<RegistroDto> bitacora = regs.stream().map(r -> new RegistroDto(r.getId(), r.getTipo(), r.getFecha(),
                r.getLectura(), r.getLitros(), r.getDescripcion(), r.isAnulado(), r.getMotivoAnulacion())).toList();
        // Los montos (alquileres, gastos) son de gestión: solo ADMIN y GERENTE.
        boolean gestion = u.gestiona();
        List<AlquilerDto> alq = gestion ? alquileres.deActivo(u.clienteId(), a) : List.of();
        return new ActivoDetalle(dto, bitacora, alq,
                gestion ? imputacion.de(u.clienteId(), Destino.ACTIVO, a.getId()) : null);
    }

    ActivoDto calcular(Activo a, List<RegistroActivo> todos, LocalDate hoy, Alquiler alquilado) {
        List<RegistroActivo> regs = todos.stream().filter(r -> !r.isAnulado())
                .sorted(Comparator.comparing(RegistroActivo::getFecha)).toList();
        boolean conMedidor = a.getMedidor() != Activo.Medidor.NINGUNO;
        Instant ahora = Instant.now();
        Instant hace30 = ahora.minus(30, ChronoUnit.DAYS);

        BigDecimal lecturaActual = conMedidor ? lecturaAl(a, regs, ahora) : null;

        // Estado: la última falla sin reparación ni mantenimiento posterior lo deja en reparación.
        EstadoActivo estado = a.isActivo() ? EstadoActivo.OPERATIVO : EstadoActivo.BAJA;
        Instant fallaDesde = null;
        String falla = null;
        RegistroActivo ultimoServicio = null;
        for (RegistroActivo r : regs) {
            switch (r.getTipo()) {
                case FALLA -> {
                    if (fallaDesde == null) {
                        fallaDesde = r.getFecha();
                        falla = r.getDescripcion();
                    }
                }
                case REPARACION -> {
                    fallaDesde = null;
                    falla = null;
                }
                case MANTENIMIENTO -> {
                    fallaDesde = null;
                    falla = null;
                    ultimoServicio = r;
                }
                default -> { }
            }
        }
        if (a.isActivo() && fallaDesde != null) {
            estado = EstadoActivo.EN_REPARACION;
        }

        // Próximo servicio: desde el último mantenimiento (o desde el alta en el sistema).
        BigDecimal baseLectura = ultimoServicio == null ? a.getLecturaInicial()
                : ultimoServicio.getLectura() != null ? ultimoServicio.getLectura()
                : lecturaAl(a, regs, ultimoServicio.getFecha());
        LocalDate baseFecha = LocalDate.ofInstant(ultimoServicio != null ? ultimoServicio.getFecha() : a.getCreadoEn(),
                AlquilerService.ZONA);
        BigDecimal proximaLectura = conMedidor && a.getServicioCada() != null ? baseLectura.add(a.getServicioCada()) : null;
        LocalDate proximaFecha = a.getServicioCadaDias() != null ? baseFecha.plusDays(a.getServicioCadaDias()) : null;
        EstadoServicio servicio = EstadoServicio.SIN_PLAN;
        if (proximaLectura != null || proximaFecha != null) {
            boolean vencido = proximaLectura != null && lecturaActual.compareTo(proximaLectura) >= 0
                    || proximaFecha != null && !hoy.isBefore(proximaFecha);
            boolean pronto = proximaLectura != null && proximaLectura.subtract(lecturaActual)
                    .compareTo(a.getServicioCada().multiply(AVISO_SERVICIO)) <= 0
                    || proximaFecha != null && ChronoUnit.DAYS.between(hoy, proximaFecha) <= AVISO_DIAS;
            servicio = vencido ? EstadoServicio.VENCIDO : pronto ? EstadoServicio.PRONTO : EstadoServicio.AL_DIA;
        }

        // Uso y combustible de los últimos 30 días.
        BigDecimal uso30 = conMedidor ? lecturaActual.subtract(lecturaAl(a, regs, hace30)) : null;
        BigDecimal litros30 = regs.stream().filter(r -> r.getLitros() != null && r.getFecha().isAfter(hace30))
                .map(RegistroActivo::getLitros).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal[] dep = depreciacion(a, hoy);
        BigDecimal consumo = uso30 != null && uso30.signum() > 0 && litros30.signum() > 0
                ? litros30.divide(uso30, 2, RoundingMode.HALF_UP) : null;

        return new ActivoDto(a.getId(), a.getNombre(), a.getTipo(), a.getMarca(), a.getModelo(), a.getSerial(),
                a.getAnio(), a.getFechaAdquisicion(), a.getValorUsd(), a.getMedidor(), a.getLecturaInicial(),
                a.getServicioCada(), a.getServicioCadaDias(), a.isActivo(), a.getObservacion(),
                estado, fallaDesde, falla, lecturaActual, ultimoServicio != null ? ultimoServicio.getFecha() : null,
                proximaLectura, proximaFecha, servicio, uso30, litros30, consumo,
                alquilado != null ? alquileres.contraparte(alquilado) : null,
                alquilado != null ? alquilado.getFin() : null,
                a.getVidaUtilAnios(), a.getValorResidualUsd(), dep == null ? null : dep[0], dep == null ? null : dep[1],
                dep == null ? null : dep[2], a.getEstablecimientoId());
    }

    /**
     * Depreciación lineal: (valor − residual) ÷ vida útil por año, desde la
     * adquisición (o el alta en el sistema) hasta hoy, sin pasar de lo depreciable.
     * Devuelve {anual, acumulada, valor en libros} o null si faltan datos.
     */
    static BigDecimal[] depreciacion(Activo a, LocalDate hoy) {
        if (a.getValorUsd() == null || a.getVidaUtilAnios() == null) {
            return null;
        }
        BigDecimal residual = a.getValorResidualUsd() == null ? BigDecimal.ZERO : a.getValorResidualUsd();
        BigDecimal depreciable = a.getValorUsd().subtract(residual).max(BigDecimal.ZERO);
        BigDecimal anual = depreciable.divide(BigDecimal.valueOf(a.getVidaUtilAnios()), 2, RoundingMode.HALF_UP);
        LocalDate desde = a.getFechaAdquisicion() != null ? a.getFechaAdquisicion()
                : LocalDate.ofInstant(a.getCreadoEn(), AlquilerService.ZONA);
        long dias = Math.max(0, ChronoUnit.DAYS.between(desde, hoy));
        BigDecimal acumulada = depreciable.multiply(BigDecimal.valueOf(dias))
                .divide(BigDecimal.valueOf(a.getVidaUtilAnios() * 365.25), 2, RoundingMode.HALF_UP)
                .min(depreciable);
        return new BigDecimal[] {anual, acumulada, a.getValorUsd().subtract(acumulada)};
    }

    /** La lectura más alta registrada hasta ese momento (o la inicial). */
    private static BigDecimal lecturaAl(Activo a, List<RegistroActivo> regs, Instant momento) {
        return regs.stream().filter(r -> r.getLectura() != null && !r.getFecha().isAfter(momento))
                .map(RegistroActivo::getLectura).reduce(a.getLecturaInicial(), BigDecimal::max);
    }

    private static String unidad(Activo.Medidor m) {
        return m == Activo.Medidor.KM ? "km" : "h";
    }

    private static String texto(BigDecimal n) {
        return n.stripTrailingZeros().toPlainString();
    }

    private Activo cargar(UUID id, UsuarioActual u) {
        return activos.findByIdAndClienteId(id, u.clienteId()).orElseThrow(() -> AlquilerService.noEncontrado("Activo"));
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }
}
