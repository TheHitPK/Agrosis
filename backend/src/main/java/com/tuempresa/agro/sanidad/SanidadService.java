package com.tuempresa.agro.sanidad;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.Animal;
import com.tuempresa.agro.produccion.AnimalRepository;
import com.tuempresa.agro.produccion.AnimalService;
import com.tuempresa.agro.produccion.EventoAnimal;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoRequest;
import com.tuempresa.agro.produccion.ProyeccionAnimal;
import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.sanidad.SanidadDtos.Agenda;
import com.tuempresa.agro.sanidad.SanidadDtos.AplicacionRequest;
import com.tuempresa.agro.sanidad.SanidadDtos.AplicacionResultado;
import com.tuempresa.agro.sanidad.SanidadDtos.DosisPendiente;
import com.tuempresa.agro.sanidad.SanidadDtos.EnRetiro;
import com.tuempresa.agro.sanidad.SanidadDtos.ProductoDto;
import com.tuempresa.agro.sanidad.SanidadDtos.ProductoRequest;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Botiquín (catálogo de productos), aplicaciones sanitarias individuales y
 * masivas, y agenda (próximas dosis y animales en retiro).
 *
 * <p>Las aplicaciones se guardan como eventos del animal (VACUNACION,
 * DESPARASITACION, TRATAMIENTO) a través de AnimalService, con una copia del
 * producto: nombre, retiro calculado y costo. Así el historial no cambia si
 * después se edita el catálogo.
 */
@Service
public class SanidadService {

    private static final int MAX_ANIMALES = 5000;

    private final ProductoSanitarioRepository productos;
    private final AnimalRepository animales;
    private final AnimalService animalService;
    private final AccesoEstablecimiento acceso;
    private final JdbcClient jdbc;

    public SanidadService(ProductoSanitarioRepository productos, AnimalRepository animales,
                          AnimalService animalService, AccesoEstablecimiento acceso, JdbcClient jdbc) {
        this.productos = productos;
        this.animales = animales;
        this.animalService = animalService;
        this.acceso = acceso;
        this.jdbc = jdbc;
    }

    // ------------------------------------------------------------------ productos

    @Transactional(readOnly = true)
    public List<ProductoDto> productos() {
        return productos.findByClienteIdAndActivoTrueOrderByNombre(UsuarioActual.requerido().clienteId()).stream()
                .map(ProductoDto::de).toList();
    }

    @Transactional
    public ProductoDto crearProducto(ProductoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        if (!u.puedeEscribir()) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Tu rol es de solo consulta");
        }
        String nombre = r.nombre().trim();
        if (productos.existsByClienteIdAndNombreIgnoreCase(u.clienteId(), nombre)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe el producto " + nombre);
        }
        return ProductoDto.de(productos.save(new ProductoSanitario(u.clienteId(), nombre, r.tipo(),
                r.principioActivo() == null || r.principioActivo().isBlank() ? null : r.principioActivo().trim(),
                r.unidad() != null ? r.unidad() : ProductoSanitario.Unidad.ml,
                r.retiroCarneDias() != null ? r.retiroCarneDias() : 0,
                r.retiroLecheDias() != null ? r.retiroLecheDias() : 0,
                r.retiroHuevoDias() != null ? r.retiroHuevoDias() : 0,
                r.costoUnidadUsd())));
    }

    // ------------------------------------------------------------------ aplicaciones

    @Transactional
    public AplicacionResultado aplicar(UUID establecimientoId, AplicacionRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (!r.tipo().aplicaProducto()) {
            throw invalido("Tipo de aplicación: VACUNACION, DESPARASITACION o TRATAMIENTO");
        }

        ProductoSanitario producto = null;
        String nombreProducto;
        if (r.productoId() != null) {
            producto = productos.findByIdAndClienteId(r.productoId(), u.clienteId())
                    .orElseThrow(() -> invalido("Producto inexistente"));
            nombreProducto = producto.getNombre();
        } else if (r.productoNombre() != null && !r.productoNombre().isBlank()) {
            nombreProducto = r.productoNombre().trim();
        } else {
            throw invalido("Indica el producto aplicado");
        }

        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();
        LocalDate dia = fecha.atZone(Periodo.ZONA).toLocalDate();
        if (r.proximaDosis() != null && !r.proximaDosis().isAfter(dia)) {
            throw invalido("La próxima dosis debe ser posterior a la aplicación");
        }

        List<Animal> seleccion = seleccionar(u, establecimientoId, r);
        // En un rodeo o la finca completa con fecha pasada, los nacidos después no se cuentan
        // (con una lista explícita, en cambio, AnimalService rechaza la fecha: ahí es un error).
        boolean porGrupo = r.animalIds() == null || r.animalIds().isEmpty();
        List<Animal> destino = porGrupo
                ? seleccion.stream()
                        .filter(a -> a.getFechaNacimiento() == null || !a.getFechaNacimiento().isAfter(dia))
                        .toList()
                : seleccion;
        if (destino.isEmpty()) {
            throw invalido("Ningún animal de la selección había nacido en la fecha de aplicación");
        }

        LocalDate retiroCarne = producto != null && producto.getRetiroCarneDias() > 0
                ? dia.plusDays(producto.getRetiroCarneDias()) : null;
        LocalDate retiroLeche = producto != null && producto.getRetiroLecheDias() > 0
                ? dia.plusDays(producto.getRetiroLecheDias()) : null;
        BigDecimal costo = producto != null && producto.getCostoUnidadUsd() != null && r.dosis() != null
                ? producto.getCostoUnidadUsd().multiply(r.dosis()).setScale(2, RoundingMode.HALF_UP) : null;

        Map<String, Object> datos = new HashMap<>();
        datos.put("producto", nombreProducto);
        if (producto != null) {
            datos.put("productoId", producto.getId().toString());
            datos.put("tipoProducto", producto.getTipo().name());
            datos.put("unidad", producto.getUnidad().name());
        }
        poner(datos, "dosis", r.dosis());
        poner(datos, "via", r.via() == null ? null : r.via().name());
        poner(datos, ProyeccionAnimal.DATO_RETIRO_CARNE, retiroCarne == null ? null : retiroCarne.toString());
        poner(datos, ProyeccionAnimal.DATO_RETIRO_LECHE, retiroLeche == null ? null : retiroLeche.toString());
        poner(datos, "proximaDosis", r.proximaDosis() == null ? null : r.proximaDosis().toString());
        poner(datos, "diagnostico", vacioANull(r.diagnostico()));
        poner(datos, "aplicadoPor", vacioANull(r.aplicadoPor()));
        poner(datos, "costoUsd", costo);

        UUID lote = r.loteId() != null ? r.loteId() : UUID.randomUUID();
        datos.put("loteAplicacion", lote.toString());

        int aplicados = 0;
        for (Animal a : destino) {
            // Id determinista por (lote, animal): reenviar el lote no duplica.
            UUID idEvento = UUID.nameUUIDFromBytes((lote + ":" + a.getId()).getBytes(StandardCharsets.UTF_8));
            EventoRequest evento = new EventoRequest(idEvento, r.tipo(), fecha, null, datos,
                    vacioANull(r.observacion()), null);
            if (animalService.registrar(a, evento, u)) {
                aplicados++;
            }
        }
        BigDecimal costoTotal = costo == null ? null : costo.multiply(BigDecimal.valueOf(aplicados));
        return new AplicacionResultado(aplicados, destino.size() - aplicados, seleccion.size() - destino.size(),
                destino.stream().map(AnimalRef::de).toList(), retiroCarne, retiroLeche, costoTotal);
    }

    /** Animales activos del establecimiento: lista explícita, un rodeo o todos. */
    private List<Animal> seleccionar(UsuarioActual u, UUID establecimientoId, AplicacionRequest r) {
        List<Animal> lista;
        if (r.animalIds() != null && !r.animalIds().isEmpty()) {
            lista = animales.findByClienteIdAndIdIn(u.clienteId(), new LinkedHashSet<>(r.animalIds()));
            if (lista.size() != new LinkedHashSet<>(r.animalIds()).size()
                    || lista.stream().anyMatch(a -> !a.getEstablecimientoId().equals(establecimientoId))) {
                throw invalido("Hay animales que no pertenecen a este establecimiento");
            }
            if (lista.stream().anyMatch(a -> a.getEstado() != Animal.Estado.ACTIVO)) {
                throw invalido("Hay animales dados de baja en la selección");
            }
        } else if (r.rodeoId() != null) {
            lista = animales.findByClienteIdAndEstablecimientoIdAndRodeoIdAndEstado(
                    u.clienteId(), establecimientoId, r.rodeoId(), Animal.Estado.ACTIVO);
        } else if (Boolean.TRUE.equals(r.todoElEstablecimiento())) {
            lista = animales.findByClienteIdAndEstablecimientoIdAndEstadoOrderByIdentificacion(
                    u.clienteId(), establecimientoId, Animal.Estado.ACTIVO);
        } else {
            throw invalido("Elige los animales, un rodeo o todo el establecimiento");
        }
        if (lista.isEmpty()) {
            throw invalido("No hay animales activos en la selección");
        }
        if (lista.size() > MAX_ANIMALES) {
            throw invalido("Máximo " + MAX_ANIMALES + " animales por aplicación");
        }
        return lista;
    }

    // ------------------------------------------------------------------ agenda

    /** Próximas dosis hasta {@code dias} días (y las vencidas de los últimos 60) y animales en retiro. */
    @Transactional(readOnly = true)
    public Agenda agenda(UUID establecimientoId, int dias) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        LocalDate hoy = LocalDate.now(Periodo.ZONA);
        LocalDate hasta = hoy.plusDays(dias);

        // Por animal y producto manda la aplicación más reciente (no anulada).
        List<DosisPendiente> dosis = jdbc.sql("""
                WITH ultimas AS (
                    SELECT DISTINCT ON (e.animal_id, coalesce(e.datos ->> 'productoId', e.datos ->> 'producto'))
                           e.animal_id, e.tipo, e.datos ->> 'producto' AS producto,
                           (e.datos ->> 'proximaDosis')::date AS proxima
                    FROM evento_animal e
                    WHERE e.cliente_id = :cliente AND e.establecimiento_id = :est
                      AND e.tipo IN ('VACUNACION', 'DESPARASITACION', 'TRATAMIENTO')
                      AND NOT EXISTS (
                          SELECT 1 FROM evento_animal an
                          WHERE an.cliente_id = e.cliente_id AND an.animal_id = e.animal_id
                            AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
                    ORDER BY e.animal_id, coalesce(e.datos ->> 'productoId', e.datos ->> 'producto'), e.fecha DESC
                )
                SELECT u.animal_id, a.identificacion, a.nombre, u.tipo, u.producto, u.proxima
                FROM ultimas u
                JOIN animal a ON a.id = u.animal_id AND a.cliente_id = :cliente
                WHERE a.estado = 'ACTIVO' AND u.proxima IS NOT NULL
                  AND u.proxima <= :hasta AND u.proxima >= :desdeVencidas
                ORDER BY u.proxima, a.identificacion
                """)
                .param("cliente", u.clienteId())
                .param("est", establecimientoId)
                .param("hasta", hasta)
                .param("desdeVencidas", hoy.minusDays(60))
                .query((rs, i) -> {
                    LocalDate f = rs.getObject("proxima", LocalDate.class);
                    return new DosisPendiente(
                            new AnimalRef(rs.getObject("animal_id", UUID.class), rs.getString("identificacion"),
                                    rs.getString("nombre")),
                            rs.getString("producto"), EventoAnimal.Tipo.valueOf(rs.getString("tipo")), f,
                            f.isBefore(hoy));
                }).list();

        List<EnRetiro> enRetiro = new ArrayList<>(jdbc.sql("""
                SELECT id, identificacion, nombre, retiro_carne_hasta, retiro_leche_hasta
                FROM animal
                WHERE cliente_id = :cliente AND establecimiento_id = :est AND estado = 'ACTIVO'
                  AND (retiro_carne_hasta >= :hoy OR retiro_leche_hasta >= :hoy)
                ORDER BY greatest(retiro_carne_hasta, retiro_leche_hasta) DESC
                """)
                .param("cliente", u.clienteId())
                .param("est", establecimientoId)
                .param("hoy", hoy)
                .query((rs, i) -> {
                    LocalDate carne = rs.getObject("retiro_carne_hasta", LocalDate.class);
                    LocalDate leche = rs.getObject("retiro_leche_hasta", LocalDate.class);
                    return new EnRetiro(new AnimalRef(rs.getObject("id", UUID.class), rs.getString("identificacion"),
                            rs.getString("nombre")),
                            carne != null && !carne.isBefore(hoy) ? carne : null,
                            leche != null && !leche.isBefore(hoy) ? leche : null);
                }).list());

        return new Agenda(hasta, dosis, enRetiro);
    }

    // ------------------------------------------------------------------ auxiliares

    private static void poner(Map<String, Object> m, String clave, Object valor) {
        if (valor != null) {
            m.put(clave, valor);
        }
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
