package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRef;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoRequest;
import com.tuempresa.agro.produccion.VentaVariosDtos.AnimalVendido;
import com.tuempresa.agro.produccion.VentaVariosDtos.LineaVendida;
import com.tuempresa.agro.produccion.VentaVariosDtos.VentaVariosRequest;
import com.tuempresa.agro.produccion.VentaVariosDtos.VentaVariosResultado;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Venta de varios animales de una vez: un evento VENTA por animal, todos en la
 * misma transacción (si uno no se puede vender, no se vende ninguno). Cada
 * evento pasa por {@link AnimalService#registrar}, así que valen las mismas
 * reglas que en la venta suelta: retiro de carne, guía SIGMAV, baja.
 */
@Service
public class VentaVariosService {

    /** Clave en {@code datos} que agrupa los eventos de una misma venta. */
    public static final String DATO_VENTA = "ventaId";

    private final AccesoEstablecimiento acceso;
    private final AnimalRepository animales;
    private final EventoAnimalRepository eventos;
    private final AnimalService animalService;

    public VentaVariosService(AccesoEstablecimiento acceso, AnimalRepository animales, EventoAnimalRepository eventos,
                              AnimalService animalService) {
        this.acceso = acceso;
        this.animales = animales;
        this.eventos = eventos;
        this.animalService = animalService;
    }

    @Transactional
    public VentaVariosResultado vender(UUID establecimientoId, VentaVariosRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (r.precioTotalUsd() != null && r.precioKgUsd() != null) {
            throw invalido("Indica el precio total o el precio por kilo, no los dos");
        }
        boolean precioGlobal = r.precioTotalUsd() != null || r.precioKgUsd() != null;
        if (precioGlobal && r.animales().stream().anyMatch(a -> a.precioUsd() != null)) {
            throw invalido("Con precio total o por kilo no se indica el precio de cada animal");
        }
        if (r.guiaId() != null && r.guiaMovilizacion() != null && !r.guiaMovilizacion().isBlank()) {
            throw invalido("Elige la guía registrada o escribe el número, no los dos");
        }

        var ids = new HashSet<UUID>();
        for (AnimalVendido v : r.animales()) {
            if (!ids.add(v.animalId())) {
                throw invalido("Un animal está repetido en la venta");
            }
        }
        Map<UUID, Animal> porId = animales.findByClienteIdAndIdIn(u.clienteId(), ids).stream()
                .collect(Collectors.toMap(Animal::getId, Function.identity()));
        if (porId.size() != ids.size()
                || porId.values().stream().anyMatch(a -> !a.getEstablecimientoId().equals(establecimientoId))) {
            throw invalido("Hay animales que no pertenecen a este establecimiento");
        }

        List<BigDecimal> precios = repartir(r, porId);
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();

        int registradas = 0;
        UUID primerEvento = null;
        List<LineaVendida> lineas = new ArrayList<>();
        for (int i = 0; i < r.animales().size(); i++) {
            AnimalVendido v = r.animales().get(i);
            Animal a = porId.get(v.animalId());
            Map<String, Object> datos = new HashMap<>();
            datos.put(DATO_VENTA, r.id().toString());
            poner(datos, "precioUsd", precios.get(i));
            poner(datos, "comprador", texto(r.comprador()));
            poner(datos, GuiasDeVenta.DATO_GUIA, r.guiaId() == null ? null : r.guiaId().toString());
            poner(datos, GuiasDeVenta.DATO_NUMERO, texto(r.guiaMovilizacion()));
            // Id determinista por (venta, animal): reenviar la venta no la duplica.
            UUID idEvento = UUID.nameUUIDFromBytes((r.id() + ":" + a.getId()).getBytes(StandardCharsets.UTF_8));
            primerEvento = primerEvento == null ? idEvento : primerEvento;
            try {
                if (animalService.registrar(a, new EventoRequest(idEvento, EventoAnimal.Tipo.VENTA, fecha, v.pesoKg(),
                        datos, texto(r.observacion()), null), u)) {
                    registradas++;
                }
            } catch (ResponseStatusException e) {
                // Se anula todo: el mensaje dice qué animal lo impidió.
                throw new ResponseStatusException(e.getStatusCode(), a.getIdentificacion() + ": " + e.getReason());
            }
            lineas.add(new LineaVendida(AnimalRef.de(a), v.pesoKg(), precios.get(i)));
        }

        String numeroGuia = eventos.findFirstByClienteIdAndId(u.clienteId(), primerEvento)
                .map(e -> e.dato(GuiasDeVenta.DATO_NUMERO)).orElse(null);
        BigDecimal total = precios.stream().filter(p -> p != null).reduce(BigDecimal.ZERO, BigDecimal::add);
        BigDecimal kg = r.animales().stream().map(AnimalVendido::pesoKg).filter(p -> p != null)
                .reduce(BigDecimal.ZERO, BigDecimal::add);
        return new VentaVariosResultado(r.id(), registradas, r.animales().size() - registradas, total, kg, numeroGuia,
                lineas);
    }

    /**
     * Precio de cada animal, en el orden de la venta. Precio total: por peso si
     * todos lo traen, si no en partes iguales; el último se lleva el redondeo
     * para que la suma dé exacta. Por kilo: peso × precio (todos con peso).
     */
    static List<BigDecimal> repartir(VentaVariosRequest r, Map<UUID, Animal> porId) {
        List<AnimalVendido> vs = r.animales();
        List<BigDecimal> precios = new ArrayList<>();
        if (r.precioKgUsd() != null) {
            for (AnimalVendido v : vs) {
                if (v.pesoKg() == null) {
                    throw invalido("Con precio por kilo hace falta el peso de " + porId.get(v.animalId()).getIdentificacion());
                }
                precios.add(v.pesoKg().multiply(r.precioKgUsd()).setScale(2, RoundingMode.HALF_UP));
            }
            return precios;
        }
        if (r.precioTotalUsd() == null) {
            vs.forEach(v -> precios.add(v.precioUsd() == null ? null : v.precioUsd().setScale(2, RoundingMode.HALF_UP)));
            return precios;
        }
        BigDecimal total = r.precioTotalUsd().setScale(2, RoundingMode.HALF_UP);
        boolean porPeso = vs.stream().allMatch(v -> v.pesoKg() != null);
        BigDecimal kgTotal = porPeso ? vs.stream().map(AnimalVendido::pesoKg).reduce(BigDecimal.ZERO, BigDecimal::add) : null;
        BigDecimal asignado = BigDecimal.ZERO;
        for (int i = 0; i < vs.size(); i++) {
            BigDecimal p;
            if (i == vs.size() - 1) {
                p = total.subtract(asignado);
            } else if (porPeso) {
                p = total.multiply(vs.get(i).pesoKg()).divide(kgTotal, 2, RoundingMode.HALF_UP);
            } else {
                p = total.divide(BigDecimal.valueOf(vs.size()), 2, RoundingMode.HALF_UP);
            }
            asignado = asignado.add(p);
            precios.add(p);
        }
        return precios;
    }

    private static void poner(Map<String, Object> datos, String clave, Object valor) {
        if (valor != null) {
            datos.put(clave, valor);
        }
    }

    private static String texto(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
