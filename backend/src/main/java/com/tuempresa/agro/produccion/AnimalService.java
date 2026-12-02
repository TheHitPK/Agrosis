package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.Period;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.EventoAnimal.Tipo;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalDetalle;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalResumen;
import com.tuempresa.agro.produccion.ProduccionDtos.CriaRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoDto;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.RazaDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoDto;
import com.tuempresa.agro.tenant.UsuarioActual;

@Service
public class AnimalService {

    /** Zona para convertir fechas de calendario (nacimientos) a instantes. */
    static final ZoneId ZONA = ZoneId.of("America/Caracas");

    /** Tolerancia para relojes de dispositivos adelantados. */
    private static final Duration TOLERANCIA_FUTURO = Duration.ofMinutes(10);

    /** Claves de {@code datos} aceptadas por tipo de evento (el resto se descarta). */
    private static final Map<Tipo, Set<String>> DATOS_PERMITIDOS = Map.ofEntries(
            Map.entry(Tipo.SERVICIO, Set.of("tipoServicio", "toro")),
            Map.entry(Tipo.DIAGNOSTICO_PRENEZ, Set.of(ProyeccionAnimal.DATO_RESULTADO, "mesesGestacion")),
            Map.entry(Tipo.PARTO, Set.of("tipoParto")),
            Map.entry(Tipo.CAMBIO_RODEO, Set.of(ProyeccionAnimal.DATO_RODEO)),
            Map.entry(Tipo.VENTA, Set.of("precioUsd", "comprador", "guiaMovilizacion")),
            Map.entry(Tipo.MUERTE, Set.of("causa")),
            Map.entry(Tipo.ANULACION, Set.of(ProyeccionAnimal.DATO_EVENTO_ANULADO, "motivo")));

    private final AccesoEstablecimiento acceso;
    private final AnimalRepository animales;
    private final EventoAnimalRepository eventos;
    private final EspecieRepository especies;
    private final RazaRepository razas;
    private final RodeoRepository rodeos;
    private final EntityManager em;

    public AnimalService(AccesoEstablecimiento acceso, AnimalRepository animales, EventoAnimalRepository eventos,
                         EspecieRepository especies, RazaRepository razas, RodeoRepository rodeos, EntityManager em) {
        this.acceso = acceso;
        this.animales = animales;
        this.eventos = eventos;
        this.especies = especies;
        this.razas = razas;
        this.rodeos = rodeos;
        this.em = em;
    }

    // ------------------------------------------------------------------
    // Consultas
    // ------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<AnimalResumen> listar(UUID establecimientoId, boolean incluirBajas) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        List<Animal> lista = incluirBajas
                ? animales.findByClienteIdAndEstablecimientoIdOrderByIdentificacion(u.clienteId(), establecimientoId)
                : animales.findByClienteIdAndEstablecimientoIdAndEstadoOrderByIdentificacion(
                        u.clienteId(), establecimientoId, Animal.Estado.ACTIVO);
        Map<UUID, Rodeo> rodeosPorId = rodeosDe(u.clienteId(), establecimientoId);
        LocalDate hoy = LocalDate.now(ZONA);
        return lista.stream().map(a -> resumen(a, rodeosPorId.get(a.getRodeoId()), hoy)).toList();
    }

    @Transactional(readOnly = true)
    public AnimalDetalle detalle(UUID animalId) {
        Animal a = buscar(animalId);
        acceso.verificarLectura(a.getEstablecimientoId());
        return armarDetalle(a);
    }

    // ------------------------------------------------------------------
    // Alta
    // ------------------------------------------------------------------

    @Transactional
    public AnimalDetalle crear(UUID establecimientoId, AnimalRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        short especieId = r.especieId() != null ? r.especieId() : Especie.BOVINO;
        Especie especie = especies.findById(especieId)
                .orElseThrow(() -> invalido("Especie inexistente"));
        if (!especie.isManejoIndividual()) {
            throw invalido(especie.getNombre() + " se maneja por lote, no por animal individual");
        }

        Instant ahora = Instant.now();
        if (r.fechaNacimiento() != null && r.fechaNacimiento().isAfter(LocalDate.now(ZONA))) {
            throw invalido("La fecha de nacimiento no puede ser futura");
        }
        Instant fechaAlta;
        if (r.origen() == Animal.Origen.NACIMIENTO) {
            if (r.fechaNacimiento() == null) {
                throw invalido("Un animal nacido en la finca requiere fecha de nacimiento");
            }
            fechaAlta = r.fechaNacimiento().atStartOfDay(ZONA).toInstant();
        } else {
            fechaAlta = r.fechaIngreso() != null ? r.fechaIngreso() : ahora;
            validarNoFutura(fechaAlta);
        }

        Animal madre = null;
        if (r.madreId() != null) {
            madre = animales.findByIdAndClienteId(r.madreId(), u.clienteId())
                    .orElseThrow(() -> invalido("Madre inexistente"));
            if (madre.getSexo() != Animal.Sexo.H || !madre.getEspecieId().equals(especieId)) {
                throw invalido("La madre debe ser una hembra de la misma especie");
            }
        }
        Rodeo rodeo = validarRodeo(r.rodeoId(), establecimientoId, u.clienteId());
        boolean conPartosPrevios = r.partosPrevios() != null && r.partosPrevios() > 0;
        if (conPartosPrevios && (r.sexo() != Animal.Sexo.H || r.origen() == Animal.Origen.NACIMIENTO)) {
            throw invalido("Los partos previos solo aplican a hembras compradas o de inventario inicial");
        }

        Animal a = nuevoAnimal(u.clienteId(), establecimientoId, especieId, r.razaId(), r.identificacion(),
                r.nombre(), r.sexo(), r.fechaNacimiento(), madre, r.origen());

        Map<String, Object> datos = new HashMap<>();
        datos.put("origen", r.origen().name());
        if (rodeo != null) {
            datos.put(ProyeccionAnimal.DATO_RODEO, rodeo.getId().toString());
        }
        if (conPartosPrevios) {
            datos.put(ProyeccionAnimal.DATO_PARTOS_PREVIOS, r.partosPrevios());
        }
        Tipo tipo = r.origen() == Animal.Origen.NACIMIENTO ? Tipo.NACIMIENTO : Tipo.INGRESO;
        em.persist(new EventoAnimal(null, fechaAlta, a, tipo, r.pesoKg(), datos, r.observacion(), u.id()));

        recalcular(a);
        return armarDetalle(a);
    }

    // ------------------------------------------------------------------
    // Eventos
    // ------------------------------------------------------------------

    @Transactional
    public AnimalDetalle registrarEvento(UUID animalId, EventoRequest r) {
        Animal a = buscar(animalId);
        UsuarioActual u = acceso.verificarEscritura(a.getEstablecimientoId());

        // Idempotencia: un reintento con el mismo id no duplica el evento.
        if (r.id() != null) {
            var previo = eventos.findFirstByClienteIdAndId(u.clienteId(), r.id());
            if (previo.isPresent()) {
                if (!previo.get().getAnimalId().equals(animalId)) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese id de evento ya existe en otro animal");
                }
                return armarDetalle(a);
            }
        }

        Tipo tipo = r.tipo();
        if (tipo.deAlta()) {
            throw invalido("El nacimiento o ingreso se registra al dar de alta el animal");
        }
        if (tipo.soloHembras() && a.getSexo() != Animal.Sexo.H) {
            throw invalido("Ese evento solo aplica a hembras");
        }

        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        validarNoFutura(fecha);
        if (a.getFechaNacimiento() != null && fecha.isBefore(a.getFechaNacimiento().atStartOfDay(ZONA).toInstant())) {
            throw invalido("La fecha es anterior al nacimiento del animal");
        }
        if (a.getEstado() != Animal.Estado.ACTIVO && tipo != Tipo.ANULACION && fecha.isAfter(a.getFechaBaja())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El animal ya fue dado de baja");
        }

        Map<String, Object> datos = filtrarDatos(tipo, r.datos());
        validarPorTipo(a, tipo, r, datos);

        if (tipo == Tipo.PARTO && r.cria() != null) {
            Animal cria = registrarCria(a, r.cria(), fecha, u);
            datos.put("criaId", cria.getId().toString());
        }

        em.persist(new EventoAnimal(r.id(), fecha, a, tipo, r.pesoKg(), datos, r.observacion(), u.id()));
        recalcular(a);
        return armarDetalle(a);
    }

    private void validarPorTipo(Animal a, Tipo tipo, EventoRequest r, Map<String, Object> datos) {
        switch (tipo) {
            case PESADA -> {
                if (r.pesoKg() == null) {
                    throw invalido("Indica el peso en kg");
                }
            }
            case DIAGNOSTICO_PRENEZ -> {
                Object res = datos.get(ProyeccionAnimal.DATO_RESULTADO);
                if (!"PRENADA".equals(res) && !"VACIA".equals(res)) {
                    throw invalido("El resultado del diagnóstico debe ser PRENADA o VACIA");
                }
            }
            case SERVICIO -> {
                Object t = datos.get("tipoServicio");
                if (t != null && !"MONTA".equals(t) && !"IA".equals(t)) {
                    throw invalido("Tipo de servicio: MONTA o IA");
                }
            }
            case CAMBIO_RODEO -> {
                Object rodeoId = datos.get(ProyeccionAnimal.DATO_RODEO);
                if (rodeoId == null) {
                    throw invalido("Indica el rodeo de destino");
                }
                validarRodeo(uuid(rodeoId.toString()), a.getEstablecimientoId(), a.getClienteId());
            }
            case ANULACION -> {
                Object eventoId = datos.get(ProyeccionAnimal.DATO_EVENTO_ANULADO);
                if (eventoId == null) {
                    throw invalido("Indica el evento a anular");
                }
                EventoAnimal original = eventos.findFirstByClienteIdAndId(a.getClienteId(), uuid(eventoId.toString()))
                        .filter(e -> e.getAnimalId().equals(a.getId()))
                        .orElseThrow(() -> invalido("El evento a anular no existe en este animal"));
                if (original.getTipo() == Tipo.ANULACION || original.getTipo().deAlta()) {
                    throw invalido("No se puede anular el alta ni otra anulación");
                }
            }
            default -> {
                // VENTA, MUERTE, PARTO, DESTETE, OBSERVACION: sin datos obligatorios.
            }
        }
        if (tipo != Tipo.PARTO && r.cria() != null) {
            throw invalido("Solo el parto puede registrar una cría");
        }
    }

    private Animal registrarCria(Animal madre, CriaRequest c, Instant fecha, UsuarioActual u) {
        Integer razaId = c.razaId() != null ? c.razaId() : (madre.getRaza() != null ? madre.getRaza().getId() : null);
        LocalDate nacimiento = fecha.atZone(ZONA).toLocalDate();
        Animal cria = nuevoAnimal(madre.getClienteId(), madre.getEstablecimientoId(), madre.getEspecieId(), razaId,
                c.identificacion(), null, c.sexo(), nacimiento, madre, Animal.Origen.NACIMIENTO);

        Map<String, Object> datos = new HashMap<>();
        datos.put("origen", Animal.Origen.NACIMIENTO.name());
        if (madre.getRodeoId() != null) {
            datos.put(ProyeccionAnimal.DATO_RODEO, madre.getRodeoId().toString()); // la cría va con la madre
        }
        em.persist(new EventoAnimal(null, fecha, cria, Tipo.NACIMIENTO, c.pesoKg(), datos, null, u.id()));
        recalcular(cria);
        return cria;
    }

    // ------------------------------------------------------------------
    // Auxiliares
    // ------------------------------------------------------------------

    private Animal nuevoAnimal(UUID clienteId, UUID establecimientoId, short especieId, Integer razaId,
                               String identificacion, String nombre, Animal.Sexo sexo, LocalDate nacimiento,
                               Animal madre, Animal.Origen origen) {
        String ident = identificacion.trim().toUpperCase();
        if (animales.existeIdentificacion(establecimientoId, especieId, ident)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "Ya existe un animal con la identificación " + ident + " en este establecimiento");
        }
        Raza raza = null;
        if (razaId != null) {
            raza = razas.findById(razaId)
                    .filter(rz -> rz.getEspecieId() == especieId
                            && (rz.getClienteId() == null || rz.getClienteId().equals(clienteId)))
                    .orElseThrow(() -> invalido("Raza inexistente para esta especie"));
        }
        Animal a = new Animal(clienteId, establecimientoId, especieId, raza, ident,
                nombre == null || nombre.isBlank() ? null : nombre.trim(), sexo, nacimiento,
                madre == null ? null : madre.getId(), origen);
        em.persist(a);
        return a;
    }

    private void recalcular(Animal a) {
        ProyeccionAnimal.aplicar(a, eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(
                a.getClienteId(), a.getId()));
    }

    private Rodeo validarRodeo(UUID rodeoId, UUID establecimientoId, UUID clienteId) {
        if (rodeoId == null) {
            return null;
        }
        return rodeos.findByIdAndClienteId(rodeoId, clienteId)
                .filter(r -> r.getEstablecimientoId().equals(establecimientoId) && r.isActivo())
                .orElseThrow(() -> invalido("El rodeo no pertenece a este establecimiento"));
    }

    private Animal buscar(UUID animalId) {
        return animales.findByIdAndClienteId(animalId, TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Animal no encontrado"));
    }

    private Map<UUID, Rodeo> rodeosDe(UUID clienteId, UUID establecimientoId) {
        return rodeos.findByClienteIdAndEstablecimientoIdOrderByNombre(clienteId, establecimientoId).stream()
                .collect(Collectors.toMap(Rodeo::getId, Function.identity()));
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

    // ------------------------------------------------------------------
    // Armado de respuestas
    // ------------------------------------------------------------------

    static AnimalResumen resumen(Animal a, Rodeo rodeo, LocalDate hoy) {
        CategoriaBovina cat = a.getEspecieId() == Especie.BOVINO
                ? CategoriaBovina.de(a.getSexo(), a.getFechaNacimiento(), a.isDestetado(), a.getNumeroPartos(), hoy)
                : null;
        Integer edad = a.getFechaNacimiento() == null ? null
                : (int) Period.between(a.getFechaNacimiento(), hoy).toTotalMonths();
        return new AnimalResumen(a.getId(), a.getEstablecimientoId(), a.getIdentificacion(), a.getNombre(),
                a.getSexo(), a.getEspecieId(), RazaDto.de(a.getRaza()), cat, cat == null ? null : cat.etiqueta(),
                edad, RodeoDto.de(rodeo), a.getEstado(), a.getPesoActualKg(), a.getFechaUltimoPeso(),
                a.getEstadoReproductivo());
    }

    private AnimalDetalle armarDetalle(Animal a) {
        List<EventoAnimal> historial =
                eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId());
        Set<String> anulados = historial.stream()
                .filter(e -> e.getTipo() == Tipo.ANULACION)
                .map(e -> e.dato(ProyeccionAnimal.DATO_EVENTO_ANULADO))
                .filter(Objects::nonNull)
                .collect(Collectors.toSet());

        List<EventoDto> eventosDto = historial.stream()
                .map(e -> new EventoDto(e.getId(), e.getFecha(), e.getTipo(), e.getPesoKg(), e.getDatos(),
                        e.getObservacion(), anulados.contains(e.getId().toString()), e.getRegistradoEn()))
                .toList();

        Rodeo rodeo = a.getRodeoId() == null ? null
                : rodeos.findByIdAndClienteId(a.getRodeoId(), a.getClienteId()).orElse(null);
        Animal madre = a.getMadreId() == null ? null
                : animales.findByIdAndClienteId(a.getMadreId(), a.getClienteId()).orElse(null);
        List<AnimalRef> crias = animales.findByClienteIdAndMadreIdOrderByFechaNacimientoDesc(a.getClienteId(), a.getId())
                .stream().map(AnimalRef::de).toList();

        return new AnimalDetalle(resumen(a, rodeo, LocalDate.now(ZONA)), a.getFechaNacimiento(), a.getOrigen(),
                AnimalRef.de(madre), crias, a.getNumeroPartos(), a.getFechaUltimoParto(), a.isDestetado(),
                a.getFechaBaja(), gdp(eventosDto), a.getQrToken(), eventosDto);
    }

    /** Ganancia diaria de peso entre las dos pesadas válidas más recientes. */
    static BigDecimal gdp(List<EventoDto> eventosDesc) {
        List<EventoDto> pesadas = eventosDesc.stream()
                .filter(e -> e.pesoKg() != null && !e.anulado())
                .limit(2)
                .toList();
        if (pesadas.size() < 2) {
            return null;
        }
        long dias = Math.round(Duration.between(pesadas.get(1).fecha(), pesadas.get(0).fecha()).toSeconds() / 86_400.0);
        if (dias < 1) {
            return null;
        }
        return pesadas.get(0).pesoKg().subtract(pesadas.get(1).pesoKg())
                .divide(BigDecimal.valueOf(dias), 3, RoundingMode.HALF_UP);
    }
}
