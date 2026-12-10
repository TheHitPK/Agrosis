package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.Period;
import java.time.ZoneId;
import java.util.Arrays;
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
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.AgroProperties;
import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.establecimiento.Establecimiento;
import com.tuempresa.agro.produccion.EventoAnimal.Tipo;
import com.tuempresa.agro.produccion.ProduccionDtos.Amamantando;
import com.tuempresa.agro.produccion.ProduccionDtos.ComoPadre;
import com.tuempresa.agro.produccion.ProduccionDtos.ProximaDosis;
import com.tuempresa.agro.produccion.ProduccionDtos.Salud;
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
    /** Datos de una aplicación de producto; los arma sanidad.AplicacionSanitariaService. */
    private static final Set<String> DATOS_APLICACION = Set.of(
            "productoId", "producto", "tipoProducto", "dosis", "unidad", "via",
            ProyeccionAnimal.DATO_RETIRO_CARNE, ProyeccionAnimal.DATO_RETIRO_LECHE,
            "proximaDosis", "aplicadoPor", "diagnostico", "costoUsd", "loteAplicacion");

    /** Cómo se obtuvo el peso de una PESADA (sin dato = báscula). */
    public static final String DATO_METODO = "metodo";
    public static final String METODO_BASCULA = "BASCULA";
    public static final String METODO_FOTO = "FOTO";
    /** En DESTETE_CAMADA: peso promedio por lechón al destete. */
    static final String DATO_PESO_DESTETE = "pesoPromedioKg";

    private static final Map<Tipo, Set<String>> DATOS_PERMITIDOS = Map.ofEntries(
            // pesoMinKg/pesoMaxKg no vienen del cliente: se copian de la estimación.
            Map.entry(Tipo.PESADA, Set.of(DATO_METODO, "estimacionId")),
            Map.entry(Tipo.SERVICIO, Set.of("tipoServicio", "toro", ProyeccionAnimal.DATO_TORO)),
            Map.entry(Tipo.VACUNACION, DATOS_APLICACION),
            Map.entry(Tipo.DESPARASITACION, DATOS_APLICACION),
            Map.entry(Tipo.TRATAMIENTO, DATOS_APLICACION),
            Map.entry(Tipo.REVISION, Set.of("diagnostico", "veterinario", ProyeccionAnimal.DATO_CONDICION,
                    ProyeccionAnimal.DATO_APETITO, "temperatura", "proximaRevision")),
            Map.entry(Tipo.DIAGNOSTICO_PRENEZ, Set.of(ProyeccionAnimal.DATO_RESULTADO, "mesesGestacion")),
            Map.entry(Tipo.PARTO, Set.of("tipoParto", ReproduccionHembra.DATO_VIVOS, ReproduccionHembra.DATO_MUERTOS,
                    ReproduccionHembra.DATO_MOMIFICADOS, "pesoCamadaKg")),
            // loteNuevo, loteCodigo y madre los pone el backend.
            Map.entry(Tipo.DESTETE_CAMADA, Set.of(ReproduccionHembra.DATO_DESTETADOS, DATO_PESO_DESTETE, "loteId",
                    "codigoLote", "proposito", "ubicacion", "precioUsd", "comprador", GuiasDeVenta.DATO_NUMERO)),
            Map.entry(Tipo.CAMBIO_RODEO, Set.of(ProyeccionAnimal.DATO_RODEO)),
            Map.entry(Tipo.VENTA, Set.of("precioUsd", "comprador", GuiasDeVenta.DATO_NUMERO, GuiasDeVenta.DATO_GUIA,
                    VentaVariosService.DATO_VENTA)),
            Map.entry(Tipo.MUERTE, Set.of("causa")),
            // origenId no viene del cliente: lo pone el backend.
            Map.entry(Tipo.TRASLADO, Set.of(ProyeccionAnimal.DATO_DESTINO, ProyeccionAnimal.DATO_RODEO,
                    ProyeccionAnimal.DATO_TRASLADO, GuiasDeVenta.DATO_GUIA, GuiasDeVenta.DATO_NUMERO)),
            Map.entry(Tipo.ANULACION, Set.of(ProyeccionAnimal.DATO_EVENTO_ANULADO, "motivo")));

    private final AccesoEstablecimiento acceso;
    private final AnimalRepository animales;
    private final EventoAnimalRepository eventos;
    private final EspecieRepository especies;
    private final RazaRepository razas;
    private final RodeoRepository rodeos;
    private final EntityManager em;
    private final GuiasDeVenta guias;
    private final LoteService lotes;
    private final String urlBaseQr;

    public AnimalService(AccesoEstablecimiento acceso, AnimalRepository animales, EventoAnimalRepository eventos,
                         EspecieRepository especies, RazaRepository razas, RodeoRepository rodeos, EntityManager em,
                         GuiasDeVenta guias, LoteService lotes, AgroProperties props) {
        this.guias = guias;
        this.lotes = lotes;
        this.urlBaseQr = props.qr().urlBase().replaceAll("/+$", "");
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

    /**
     * Página del hato con búsqueda y categoría resueltas en el servidor (la
     * categoría se calcula en Java con la edad, como en el listado completo).
     * Los totales son de la finca entera para el panel de resumen.
     */
    @Transactional(readOnly = true)
    public ProduccionDtos.PaginaAnimales pagina(UUID establecimientoId, boolean incluirBajas, String q,
                                                String categoria, int desde, int tamano) {
        List<AnimalResumen> todos = listar(establecimientoId, incluirBajas);
        List<AnimalResumen> activos = todos.stream().filter(a -> a.estado() == Animal.Estado.ACTIVO).toList();
        Map<String, Integer> porCategoria = new java.util.LinkedHashMap<>();
        for (AnimalResumen a : activos) {
            if (a.categoriaEtiqueta() != null) {
                porCategoria.merge(a.categoriaEtiqueta(), 1, Integer::sum);
            }
        }
        int prenadas = (int) activos.stream()
                .filter(a -> a.estadoReproductivo() == Animal.EstadoReproductivo.PRENADA).count();
        String texto = q == null ? "" : q.trim().toLowerCase(java.util.Locale.ROOT);
        List<AnimalResumen> filtrados = todos.stream()
                .filter(a -> categoria == null || categoria.isBlank() || categoria.equalsIgnoreCase(a.categoriaEtiqueta())
                        || (a.categoria() != null && categoria.equalsIgnoreCase(a.categoria().name())))
                .filter(a -> texto.isEmpty() || a.identificacion().toLowerCase(java.util.Locale.ROOT).contains(texto)
                        || (a.nombre() != null && a.nombre().toLowerCase(java.util.Locale.ROOT).contains(texto)))
                .toList();
        int inicio = Math.min(Math.max(desde, 0), filtrados.size());
        int fin = Math.min(inicio + Math.clamp(tamano, 1, 500), filtrados.size());
        return new ProduccionDtos.PaginaAnimales(filtrados.subList(inicio, fin), inicio, filtrados.size(),
                activos.size(), prenadas, porCategoria);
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
        if (r.id() != null) {
            // Reintento de un alta hecha sin señal: devuelve el animal ya creado.
            var previo = animales.findById(r.id());
            if (previo.isPresent()) {
                Animal a = previo.get();
                if (!a.getClienteId().equals(u.clienteId()) || !a.getIdentificacion()
                        .equals(r.identificacion().trim().toUpperCase())) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese id de animal ya existe");
                }
                acceso.verificarLectura(a.getEstablecimientoId()); // pudo trasladarse después
                return armarDetalle(a);
            }
        }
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

        Animal a = nuevoAnimal(r.id(), u.clienteId(), establecimientoId, especieId, r.razaId(), r.identificacion(),
                r.nombre(), r.sexo(), r.fechaNacimiento(), madre, null, r.origen());
        if (r.costoInicialUsd() != null) {
            if (r.origen() == Animal.Origen.NACIMIENTO) {
                throw invalido("Un animal nacido en la finca no tiene precio de compra");
            }
            a.fijarCostoInicial(r.costoInicialUsd());
        }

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
        if (r.tipo().aplicaProducto()) {
            throw invalido("Las vacunas, desparasitaciones y tratamientos se registran en /api/sanidad/aplicaciones");
        }
        Animal a = buscar(animalId);
        UsuarioActual u = acceso.verificarEscritura(a.getEstablecimientoId());
        registrar(a, r, u);
        return armarDetalle(a);
    }

    /**
     * Núcleo del registro de un evento, sin armar la ficha. Lo usa también
     * sanidad para las aplicaciones (individuales y masivas). El llamador ya
     * verificó el acceso de escritura al establecimiento del animal.
     *
     * @return false si el evento ya existía (reintento con el mismo id).
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public boolean registrar(Animal a, EventoRequest r, UsuarioActual u) {
        // Idempotencia: un reintento con el mismo id no duplica el evento.
        if (r.id() != null) {
            var previo = eventos.findFirstByClienteIdAndId(u.clienteId(), r.id());
            if (previo.isPresent()) {
                if (!previo.get().getAnimalId().equals(a.getId())) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT, "Ese id de evento ya existe en otro animal");
                }
                return false;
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
        validarPorTipo(a, tipo, r, datos, fecha);

        if (tipo == Tipo.PARTO && r.cria() != null) {
            Animal cria = registrarCria(a, r.cria(), fecha, u);
            datos.put("criaId", cria.getId().toString());
        }
        UUID id = r.id() != null ? r.id() : UUID.randomUUID();
        if (tipo == Tipo.DESTETE_CAMADA) {
            destetarCamada(a, id, fecha, datos, u);
        }
        if (tipo == Tipo.ANULACION) {
            EventoAnimal original = eventos.findFirstByClienteIdAndId(a.getClienteId(),
                    uuid(datos.get(ProyeccionAnimal.DATO_EVENTO_ANULADO).toString())).orElseThrow();
            if (original.getTipo() == Tipo.DESTETE_CAMADA && original.dato("loteId") != null) {
                lotes.deshacerCamada(a.getClienteId(), UUID.fromString(original.dato("loteId")), original.getId(),
                        Boolean.parseBoolean(original.dato("loteNuevo")), fecha, u);
            }
        }

        em.persist(new EventoAnimal(id, fecha, a, tipo, r.pesoKg(), datos, r.observacion(), u.id()));
        recalcular(a);
        return true;
    }

    private void validarPorTipo(Animal a, Tipo tipo, EventoRequest r, Map<String, Object> datos, Instant fecha) {
        switch (tipo) {
            case VENTA -> {
                LocalDate dia = fecha.atZone(ZONA).toLocalDate();
                LocalDate retiro = retiroCarneAl(a, fecha);
                if (retiro != null && !dia.isAfter(retiro)) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT,
                            "El animal está en período de retiro de carne hasta el " + retiro
                                    + " por un medicamento aplicado: no se puede vender para consumo antes de esa fecha");
                }
                guias.exigirSiCorresponde(a.getClienteId(), datos);
                Object guiaId = datos.get(GuiasDeVenta.DATO_GUIA);
                if (guiaId != null) {
                    datos.put(GuiasDeVenta.DATO_NUMERO, guias.validar(a.getClienteId(), a.getEstablecimientoId(),
                            guiaId.toString(), a.getId(), null, 1, dia));
                }
            }
            case REVISION -> {
                Object cc = datos.get(ProyeccionAnimal.DATO_CONDICION);
                if (cc != null) {
                    double v = numero(cc, "condición corporal");
                    if (v < 1 || v > 5) {
                        throw invalido("La condición corporal va de 1 a 5");
                    }
                }
                Object apetito = datos.get(ProyeccionAnimal.DATO_APETITO);
                if (apetito != null && Arrays.stream(Animal.Apetito.values()).noneMatch(x -> x.name().equals(apetito))) {
                    throw invalido("Apetito: NORMAL, BAJO o NO_COME");
                }
                Object temp = datos.get("temperatura");
                if (temp != null) {
                    double t = numero(temp, "temperatura");
                    if (t < 34 || t > 44) {
                        throw invalido("Temperatura fuera de rango (34–44 °C)");
                    }
                }
                if (cc == null && apetito == null && temp == null && datos.get("diagnostico") == null
                        && (r.observacion() == null || r.observacion().isBlank())) {
                    throw invalido("La revisión necesita al menos un dato: condición, apetito, temperatura o diagnóstico");
                }
            }
            case PESADA -> {
                if (r.pesoKg() == null) {
                    throw invalido("Indica el peso en kg");
                }
                validarMetodoPeso(a, datos);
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
                Object toroId = datos.get(ProyeccionAnimal.DATO_TORO);
                if (toroId != null) {
                    Animal toro = animales.findByIdAndClienteId(uuid(toroId.toString()), a.getClienteId())
                            .orElseThrow(() -> invalido("Toro inexistente"));
                    if (toro.getSexo() != Animal.Sexo.M || !toro.getEspecieId().equals(a.getEspecieId())) {
                        throw invalido("El toro debe ser un macho de la misma especie");
                    }
                    datos.put("toro", toro.getIdentificacion()); // texto legible para el historial
                }
            }
            case CAMBIO_RODEO -> {
                Object rodeoId = datos.get(ProyeccionAnimal.DATO_RODEO);
                if (rodeoId == null) {
                    throw invalido("Indica el rodeo de destino");
                }
                validarRodeo(uuid(rodeoId.toString()), a.getEstablecimientoId(), a.getClienteId());
            }
            case TRASLADO -> validarTraslado(a, datos, fecha);
            case PARTO -> {
                Integer vivos = entero(datos, ReproduccionHembra.DATO_VIVOS, "nacidos vivos", 30);
                entero(datos, ReproduccionHembra.DATO_MUERTOS, "nacidos muertos", 30);
                entero(datos, ReproduccionHembra.DATO_MOMIFICADOS, "momificados", 30);
                Object peso = datos.get("pesoCamadaKg");
                if (peso != null && (numero(peso, "peso de la camada") <= 0 || numero(peso, "peso de la camada") > 60)) {
                    throw invalido("El peso de la camada va en kg (toda la camada al nacer, hasta 60)");
                }
                if (a.getEspecieId() == Especie.PORCINO && vivos == null) {
                    throw invalido("Indica cuántos lechones nacieron vivos");
                }
                if (a.getEspecieId() == Especie.PORCINO && ReproduccionHembra.camadaAlPie(historialDe(a)) != null) {
                    throw new ResponseStatusException(HttpStatus.CONFLICT,
                            "La cerda tiene una camada sin destetar: registra primero el destete");
                }
            }
            case DESTETE_CAMADA -> validarDesteteCamada(a, datos, fecha);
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
                if (original.getTipo() == Tipo.TRASLADO) {
                    validarAnulacionTraslado(a, original);
                }
                if (original.getTipo() == Tipo.VENTA) {
                    guias.verificarSinNotaDeEntrega(a.getClienteId(), original.getId());
                }
                if (original.getTipo() == Tipo.DESTETE_CAMADA) {
                    Set<String> anul = anulados(historialDe(a));
                    boolean partoDespues = historialDe(a).stream().anyMatch(e -> e.getTipo() == Tipo.PARTO
                            && e.getFecha().isAfter(original.getFecha()) && !anul.contains(e.getId().toString()));
                    if (partoDespues) {
                        throw new ResponseStatusException(HttpStatus.CONFLICT,
                                "La cerda volvió a parir después de ese destete: anula primero ese parto");
                    }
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

    private List<EventoAnimal> historialDe(Animal a) {
        return eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId());
    }

    /** Entero opcional entre 0 y {@code max}; lo deja guardado como entero. */
    private static Integer entero(Map<String, Object> datos, String clave, String campo, int max) {
        Object v = datos.get(clave);
        if (v == null) {
            return null;
        }
        double d = numero(v, campo);
        if (d < 0 || d > max || d != Math.floor(d)) {
            throw invalido("Valor inválido para " + campo + " (entero de 0 a " + max + ")");
        }
        datos.put(clave, (int) d);
        return (int) d;
    }

    /**
     * Destete de la camada de una cerda: tiene que haber un parto sin destetar
     * anterior a la fecha. Los lechones van a un lote abierto ({@code loteId}) o
     * a uno nuevo (código opcional), y se pueden vender ese mismo día
     * ({@code precioUsd}, solo con lote nuevo).
     */
    private void validarDesteteCamada(Animal a, Map<String, Object> datos, Instant fecha) {
        if (a.getEspecieId() != Especie.PORCINO) {
            throw invalido("El destete de camada es de cerdas; en las otras especies se desteta cada cría");
        }
        ReproduccionHembra.CamadaAlPie camada = ReproduccionHembra.camadaAlPie(historialDe(a));
        if (camada == null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "La cerda no tiene una camada sin destetar");
        }
        LocalDate dia = fecha.atZone(ZONA).toLocalDate();
        if (dia.isBefore(camada.parto())) {
            throw invalido("El destete no puede ser anterior al parto (" + camada.parto() + ")");
        }
        Integer destetados = entero(datos, ReproduccionHembra.DATO_DESTETADOS, "lechones destetados", 40);
        if (destetados == null) {
            throw invalido("Indica cuántos lechones se destetaron");
        }
        Object peso = datos.get(DATO_PESO_DESTETE);
        if (peso != null && (numero(peso, "peso al destete") <= 0 || numero(peso, "peso al destete") > 40)) {
            throw invalido("El peso al destete es por lechón (promedio), hasta 40 kg");
        }
        Object proposito = datos.get("proposito");
        if (proposito != null && !"LEVANTE".equals(proposito) && !"ENGORDE".equals(proposito)) {
            throw invalido("El lote de los lechones es de LEVANTE o de ENGORDE");
        }
        boolean venta = datos.get("precioUsd") != null;
        if (venta && numero(datos.get("precioUsd"), "precio") < 0) {
            throw invalido("El precio no puede ser negativo");
        }
        if (venta && datos.get("loteId") != null) {
            throw invalido("La venta al destete va sin lote: los lechones se venden directo");
        }
        if (destetados == 0 && (venta || datos.get("loteId") != null)) {
            throw invalido("Sin lechones destetados no hay nada que llevar al lote ni vender");
        }
        if (datos.get("loteId") != null) {
            uuid(datos.get("loteId").toString());
        }
    }

    /** Lleva los lechones al lote (y los vende, si corresponde); deja en el destete el lote al que fueron. */
    private void destetarCamada(Animal a, UUID desteteId, Instant fecha, Map<String, Object> datos, UsuarioActual u) {
        int destetados = (Integer) datos.get(ReproduccionHembra.DATO_DESTETADOS);
        if (destetados == 0) {
            return;
        }
        LocalDate dia = fecha.atZone(ZONA).toLocalDate();
        ReproduccionHembra.CamadaAlPie camada = ReproduccionHembra.camadaAlPie(historialDe(a));
        int edad = (int) java.time.temporal.ChronoUnit.DAYS.between(camada.parto(), dia);
        Object peso = datos.get(DATO_PESO_DESTETE);
        Object loteId = datos.get("loteId");
        Object codigo = datos.get("codigoLote");
        String cod = codigo == null || codigo.toString().isBlank()
                ? a.getIdentificacion() + "-" + dia.format(java.time.format.DateTimeFormatter.BASIC_ISO_DATE)
                : codigo.toString().trim();
        if (cod.length() > 40) {
            throw invalido("El código del lote es muy largo (máximo 40)");
        }
        Object proposito = datos.get("proposito");
        LoteService.CamadaEnLote destino = lotes.recibirCamada(a, desteteId, fecha, destetados,
                peso == null ? null : new BigDecimal(peso.toString()),
                loteId == null ? null : UUID.fromString(loteId.toString()), cod,
                proposito == null ? null : Lote.Proposito.valueOf(proposito.toString()),
                datos.get("ubicacion") == null ? null : datos.get("ubicacion").toString(), edad, u);
        datos.put("loteId", destino.lote().getId().toString());
        datos.put("loteCodigo", destino.lote().getCodigo());
        datos.put("loteNuevo", destino.nuevo());
        datos.remove("codigoLote");
        if (datos.get("precioUsd") != null) {
            Map<String, Object> venta = new HashMap<>();
            venta.put("precioUsd", datos.get("precioUsd"));
            if (datos.get("comprador") != null) {
                venta.put("comprador", datos.get("comprador"));
            }
            // Número de guía escrito a mano (el lote nace hoy: no puede estar en una guía registrada).
            if (datos.get(GuiasDeVenta.DATO_NUMERO) != null) {
                venta.put(GuiasDeVenta.DATO_NUMERO, datos.get(GuiasDeVenta.DATO_NUMERO));
            }
            lotes.venderCamada(destino.lote(), desteteId, fecha, destetados, venta);
        }
    }

    /**
     * Pesada por foto: debe traer la estimación (del mismo animal) y se le copia
     * el rango, para que el historial muestre que es un peso aproximado.
     */
    private void validarMetodoPeso(Animal a, Map<String, Object> datos) {
        Object metodo = datos.get(DATO_METODO);
        if (metodo != null && !METODO_BASCULA.equals(metodo) && !METODO_FOTO.equals(metodo)) {
            throw invalido("Método de pesaje: BASCULA o FOTO");
        }
        Object estimacionId = datos.get("estimacionId");
        if (estimacionId == null) {
            if (METODO_FOTO.equals(metodo)) {
                throw invalido("Un peso por foto necesita la estimación de la que sale");
            }
            return;
        }
        EstimacionPeso e = em.find(EstimacionPeso.class, uuid(estimacionId.toString()));
        if (e == null || !e.getClienteId().equals(a.getClienteId()) || !e.getAnimalId().equals(a.getId())) {
            throw invalido("La estimación por foto no es de este animal");
        }
        datos.put(DATO_METODO, METODO_FOTO);
        datos.put("pesoMinKg", e.getPesoMinKg());
        datos.put("pesoMaxKg", e.getPesoMaxKg());
    }

    /**
     * Paso a otra finca del mismo cliente. Hace falta poder escribir en las dos;
     * el arete no puede repetirse en el destino y la historia no se reordena: el
     * traslado va después del alta y del último traslado.
     */
    private void validarTraslado(Animal a, Map<String, Object> datos, Instant fecha) {
        Object destino = datos.get(ProyeccionAnimal.DATO_DESTINO);
        if (destino == null) {
            throw invalido("Indica la finca de destino");
        }
        UUID destinoId = uuid(destino.toString());
        if (destinoId.equals(a.getEstablecimientoId())) {
            throw invalido("El animal ya está en esa finca");
        }
        if (a.getEstado() != Animal.Estado.ACTIVO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El animal ya fue dado de baja");
        }
        verificarFinca(destinoId, "La finca de destino no existe o no tienes acceso a ella");

        List<EventoAnimal> historial =
                eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId());
        Set<String> anulados = anulados(historial);
        historial.stream()
                .filter(e -> (e.getTipo().deAlta() || e.getTipo() == Tipo.TRASLADO)
                        && !anulados.contains(e.getId().toString()))
                .findFirst()
                .filter(e -> !fecha.isAfter(e.getFecha()))
                .ifPresent(e -> {
                    throw new ResponseStatusException(HttpStatus.CONFLICT, "El traslado tiene que ser posterior al "
                            + (e.getTipo() == Tipo.TRASLADO ? "último traslado" : "alta") + " ("
                            + e.getFecha().atZone(ZONA).toLocalDate() + ")");
                });
        if (animales.existeIdentificacion(destinoId, a.getEspecieId(), a.getIdentificacion())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "En la finca de destino ya hay un animal con la identificación " + a.getIdentificacion());
        }
        Object rodeoId = datos.get(ProyeccionAnimal.DATO_RODEO);
        if (rodeoId != null) {
            try {
                validarRodeo(uuid(rodeoId.toString()), destinoId, a.getClienteId());
            } catch (ResponseStatusException e) {
                throw invalido("El rodeo no es de la finca de destino");
            }
        }
        Object guiaId = datos.get(GuiasDeVenta.DATO_GUIA);
        if (guiaId != null) {
            datos.put(GuiasDeVenta.DATO_NUMERO, guias.validarTraslado(a.getClienteId(), a.getEstablecimientoId(),
                    guiaId.toString(), a.getId(), fecha.atZone(ZONA).toLocalDate()));
        }
        datos.put(ProyeccionAnimal.DATO_ORIGEN, a.getEstablecimientoId().toString());
        // Nombres legibles para el historial (como el número de la guía).
        datos.put("fincaOrigen", em.find(Establecimiento.class, a.getEstablecimientoId()).getNombre());
        datos.put("fincaDestino", em.find(Establecimiento.class, destinoId).getNombre());
    }

    /**
     * Anular un traslado devuelve el animal a la finca anterior: hay que poder
     * escribir en ella, que el arete siga libre allí y que no quede en un rodeo
     * de la otra finca (si después se cambió de rodeo, se anula eso primero).
     */
    private void validarAnulacionTraslado(Animal a, EventoAnimal traslado) {
        List<EventoAnimal> sinEl = eventos
                .findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId()).stream()
                .filter(e -> !e.getId().equals(traslado.getId()))
                .toList();
        ProyeccionAnimal.Estado p = ProyeccionAnimal.calcular(sinEl);
        if (p.rodeoId != null && rodeos.findByIdAndClienteId(p.rodeoId, a.getClienteId())
                .filter(r -> r.getEstablecimientoId().equals(p.establecimientoId)).isEmpty()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "Después del traslado se cambió de rodeo: anula primero ese cambio");
        }
        if (p.establecimientoId.equals(a.getEstablecimientoId())) {
            return;
        }
        verificarFinca(p.establecimientoId, "No tienes acceso a la finca a la que volvería el animal");
        if (animales.existeIdentificacion(p.establecimientoId, a.getEspecieId(), a.getIdentificacion())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "En la finca anterior ya hay otro animal con la identificación " + a.getIdentificacion());
        }
    }

    private void verificarFinca(UUID establecimientoId, String mensaje) {
        try {
            acceso.verificarEscritura(establecimientoId);
        } catch (ResponseStatusException e) {
            throw new ResponseStatusException(e.getStatusCode(), mensaje);
        }
    }

    private Animal registrarCria(Animal madre, CriaRequest c, Instant fecha, UsuarioActual u) {
        Integer razaId = c.razaId() != null ? c.razaId() : (madre.getRaza() != null ? madre.getRaza().getId() : null);
        LocalDate nacimiento = fecha.atZone(ZONA).toLocalDate();
        Animal cria = nuevoAnimal(null, madre.getClienteId(), madre.getEstablecimientoId(), madre.getEspecieId(), razaId,
                c.identificacion(), null, c.sexo(), nacimiento, madre, padreProbable(madre, fecha),
                Animal.Origen.NACIMIENTO);

        Map<String, Object> datos = new HashMap<>();
        datos.put("origen", Animal.Origen.NACIMIENTO.name());
        if (madre.getRodeoId() != null) {
            datos.put(ProyeccionAnimal.DATO_RODEO, madre.getRodeoId().toString()); // la cría va con la madre
        }
        em.persist(new EventoAnimal(null, fecha, cria, Tipo.NACIMIENTO, c.pesoKg(), datos, null, u.id()));
        recalcular(cria);
        return cria;
    }

    /** Toro del último servicio vigente (no anulado) de la madre antes del parto. */
    private UUID padreProbable(Animal madre, Instant parto) {
        List<EventoAnimal> historial =
                eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(madre.getClienteId(), madre.getId());
        Set<String> anulados = anulados(historial);
        return historial.stream()
                .filter(e -> e.getTipo() == Tipo.SERVICIO && e.getFecha().isBefore(parto)
                        && e.dato(ProyeccionAnimal.DATO_TORO) != null && !anulados.contains(e.getId().toString()))
                .findFirst()
                .map(e -> UUID.fromString(e.dato(ProyeccionAnimal.DATO_TORO)))
                .orElse(null);
    }

    /**
     * Retiro de carne vigente en {@code fecha}: solo cuentan las aplicaciones
     * anteriores (una venta vieja cargada tarde no la frena un tratamiento de hoy).
     */
    private LocalDate retiroCarneAl(Animal a, Instant fecha) {
        if (a.getRetiroCarneHasta() == null) {
            return null;
        }
        List<EventoAnimal> historial =
                eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId());
        Set<String> anulados = anulados(historial);
        return historial.stream()
                .filter(e -> !e.getFecha().isAfter(fecha) && !anulados.contains(e.getId().toString()))
                .map(e -> e.dato(ProyeccionAnimal.DATO_RETIRO_CARNE))
                .filter(java.util.Objects::nonNull)
                .map(LocalDate::parse)
                .max(LocalDate::compareTo)
                .orElse(null);
    }

    private static Set<String> anulados(List<EventoAnimal> historial) {
        return historial.stream()
                .filter(e -> e.getTipo() == Tipo.ANULACION)
                .map(e -> e.dato(ProyeccionAnimal.DATO_EVENTO_ANULADO))
                .filter(Objects::nonNull)
                .collect(Collectors.toSet());
    }

    private static double numero(Object v, String campo) {
        try {
            return Double.parseDouble(v.toString());
        } catch (NumberFormatException e) {
            throw invalido("Valor inválido para " + campo + ": " + v);
        }
    }

    // ------------------------------------------------------------------
    // Auxiliares
    // ------------------------------------------------------------------

    private Animal nuevoAnimal(UUID id, UUID clienteId, UUID establecimientoId, short especieId, Integer razaId,
                               String identificacion, String nombre, Animal.Sexo sexo, LocalDate nacimiento,
                               Animal madre, UUID padreId, Animal.Origen origen) {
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
        Animal a = new Animal(id, clienteId, establecimientoId, especieId, raza, ident,
                nombre == null || nombre.isBlank() ? null : nombre.trim(), sexo, nacimiento,
                madre == null ? null : madre.getId(), padreId, origen);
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
        String etiqueta = cat != null ? cat.etiqueta()
                : a.getEspecieId() == Especie.PORCINO ? CategoriaPorcina.de(a.getSexo(), a.getFechaNacimiento(),
                        a.isDestetado(), a.getNumeroPartos(), hoy).etiqueta()
                : null;
        Integer edad = a.getFechaNacimiento() == null ? null
                : (int) Period.between(a.getFechaNacimiento(), hoy).toTotalMonths();
        return new AnimalResumen(a.getId(), a.getEstablecimientoId(), a.getIdentificacion(), a.getNombre(),
                a.getSexo(), a.getEspecieId(), RazaDto.de(a.getRaza()), cat, etiqueta,
                edad, RodeoDto.de(rodeo), a.getEstado(), a.getPesoActualKg(), a.getFechaUltimoPeso(),
                a.getEstadoReproductivo(), a.enRetiroCarne(hoy) ? a.getRetiroCarneHasta() : null,
                a.getCondicionCorporal(), a.getFotoId());
    }

    @Transactional(readOnly = true)
    public AnimalDetalle armarDetalle(Animal a) {
        LocalDate hoy = LocalDate.now(ZONA);
        List<EventoAnimal> historial =
                eventos.findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(a.getClienteId(), a.getId());
        Set<String> anulados = anulados(historial);

        List<EventoDto> eventosDto = historial.stream()
                .map(e -> new EventoDto(e.getId(), e.getFecha(), e.getTipo(), e.getPesoKg(), e.getDatos(),
                        e.getObservacion(), anulados.contains(e.getId().toString()), e.getRegistradoEn()))
                .toList();

        Rodeo rodeo = a.getRodeoId() == null ? null
                : rodeos.findByIdAndClienteId(a.getRodeoId(), a.getClienteId()).orElse(null);
        Animal madre = a.getMadreId() == null ? null
                : animales.findByIdAndClienteId(a.getMadreId(), a.getClienteId()).orElse(null);
        Animal padre = a.getPadreId() == null ? null
                : animales.findByIdAndClienteId(a.getPadreId(), a.getClienteId()).orElse(null);
        List<Animal> criasMadre = animales.findByClienteIdAndMadreIdOrderByFechaNacimientoDesc(a.getClienteId(), a.getId());

        // Amamantando: la cría más reciente sigue viva, sin destetar y con menos de 10 meses.
        Amamantando amamantando = null;
        if (a.getSexo() == Animal.Sexo.H && !criasMadre.isEmpty()) {
            Animal ultima = criasMadre.getFirst();
            if (ultima.getEstado() == Animal.Estado.ACTIVO && !ultima.isDestetado() && ultima.getFechaNacimiento() != null
                    && Period.between(ultima.getFechaNacimiento(), hoy).toTotalMonths() < 10) {
                amamantando = new Amamantando(AnimalRef.de(ultima),
                        (int) java.time.temporal.ChronoUnit.DAYS.between(ultima.getFechaNacimiento(), hoy));
            }
        }

        ComoPadre comoPadre = null;
        if (a.getSexo() == Animal.Sexo.M) {
            List<Animal> hijos = animales.findByClienteIdAndPadreIdOrderByFechaNacimientoDesc(a.getClienteId(), a.getId());
            comoPadre = new ComoPadre(
                    (int) eventos.contarServiciosComoToro(a.getClienteId(), a.getId().toString()),
                    hijos.size(),
                    hijos.stream().limit(10).map(AnimalRef::de).toList());
        }

        Salud salud = new Salud(
                a.enRetiroCarne(hoy) ? a.getRetiroCarneHasta() : null,
                a.getRetiroLecheHasta() != null && !hoy.isAfter(a.getRetiroLecheHasta()) ? a.getRetiroLecheHasta() : null,
                a.getCondicionCorporal(), a.getApetito(), a.getFechaUltimaRevision(),
                proximasDosis(historial, anulados, hoy));

        return new AnimalDetalle(resumen(a, rodeo, hoy), a.getFechaNacimiento(), a.getOrigen(),
                AnimalRef.de(madre), AnimalRef.de(padre), criasMadre.stream().map(AnimalRef::de).toList(),
                a.getNumeroPartos(), a.getFechaUltimoParto(), a.isDestetado(), a.getFechaBaja(), gdp(eventosDto),
                a.getQrToken(), urlQr(a), salud, amamantando, comoPadre,
                a.getSexo() == Animal.Sexo.H
                        ? ReproduccionHembra.calcular(a.getEspecieId(), a.getEstadoReproductivo(), historial, hoy)
                        : null,
                eventosDto);
    }

    /** Lo que va impreso en el QR del arete. Abre la app en la ficha del animal (con sesión iniciada). */
    public String urlQr(Animal a) {
        return urlBaseQr + "/#/a/" + a.getQrToken();
    }

    /**
     * Próxima dosis por producto: manda la aplicación más reciente de cada
     * producto; si esa trae fecha de próxima dosis, queda pendiente.
     */
    static List<ProximaDosis> proximasDosis(List<EventoAnimal> historialDesc, Set<String> anulados, LocalDate hoy) {
        Map<String, EventoAnimal> ultimaPorProducto = new java.util.LinkedHashMap<>();
        for (EventoAnimal e : historialDesc) {
            if (!e.getTipo().aplicaProducto() || anulados.contains(e.getId().toString())) {
                continue;
            }
            String clave = e.dato("productoId") != null ? e.dato("productoId") : e.dato("producto");
            if (clave != null) {
                ultimaPorProducto.putIfAbsent(clave, e);
            }
        }
        return ultimaPorProducto.values().stream()
                .filter(e -> e.dato("proximaDosis") != null)
                .map(e -> {
                    LocalDate f = LocalDate.parse(e.dato("proximaDosis"));
                    return new ProximaDosis(e.dato("producto"), e.getTipo(), f, f.isBefore(hoy));
                })
                .sorted(java.util.Comparator.comparing(ProximaDosis::fecha))
                .toList();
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
