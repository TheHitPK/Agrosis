package com.tuempresa.agro.produccion;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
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
import com.tuempresa.agro.produccion.TrasladoDtos.TrasladoRequest;
import com.tuempresa.agro.produccion.TrasladoDtos.TrasladoResultado;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Traslado de varios animales a otra finca propia: un evento TRASLADO por
 * animal, todos en la misma transacción (si uno no puede moverse, no se mueve
 * ninguno). Cada evento pasa por {@link AnimalService#registrar}, que valida
 * el destino, el arete, el rodeo y la guía.
 */
@Service
public class TrasladoService {

    private final AccesoEstablecimiento acceso;
    private final AnimalRepository animales;
    private final EventoAnimalRepository eventos;
    private final AnimalService animalService;

    public TrasladoService(AccesoEstablecimiento acceso, AnimalRepository animales, EventoAnimalRepository eventos,
                           AnimalService animalService) {
        this.acceso = acceso;
        this.animales = animales;
        this.eventos = eventos;
        this.animalService = animalService;
    }

    @Transactional
    public TrasladoResultado trasladar(UUID establecimientoId, TrasladoRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        var ids = new LinkedHashSet<UUID>(r.animalIds());
        if (ids.size() != r.animalIds().size()) {
            throw invalido("Un animal está repetido en el traslado");
        }
        Map<UUID, Animal> porId = animales.findByClienteIdAndIdIn(u.clienteId(), ids).stream()
                .collect(Collectors.toMap(Animal::getId, Function.identity()));
        if (porId.size() != ids.size()) {
            throw invalido("Hay animales que no existen");
        }
        Instant fecha = r.fecha() != null ? r.fecha() : Instant.now();

        int registrados = 0;
        String numeroGuia = null;
        List<AnimalRef> movidos = new ArrayList<>();
        for (UUID animalId : ids) {
            Animal a = porId.get(animalId);
            // Id determinista por (traslado, animal): reenviar el traslado no lo duplica.
            UUID idEvento = UUID.nameUUIDFromBytes((r.id() + ":" + animalId).getBytes(StandardCharsets.UTF_8));
            var previo = eventos.findFirstByClienteIdAndId(u.clienteId(), idEvento);
            if (previo.isPresent()) {
                // Reintento: el animal ya está en el destino.
                numeroGuia = previo.get().dato(GuiasDeVenta.DATO_NUMERO);
                movidos.add(AnimalRef.de(a));
                continue;
            }
            if (!a.getEstablecimientoId().equals(establecimientoId)) {
                throw invalido(a.getIdentificacion() + ": no está en esta finca");
            }
            Map<String, Object> datos = new HashMap<>();
            datos.put(ProyeccionAnimal.DATO_TRASLADO, r.id().toString());
            datos.put(ProyeccionAnimal.DATO_DESTINO, r.destinoId().toString());
            if (r.rodeoId() != null) {
                datos.put(ProyeccionAnimal.DATO_RODEO, r.rodeoId().toString());
            }
            if (r.guiaId() != null) {
                datos.put(GuiasDeVenta.DATO_GUIA, r.guiaId().toString());
            }
            String obs = r.observacion() == null || r.observacion().isBlank() ? null : r.observacion().trim();
            try {
                animalService.registrar(a, new EventoRequest(idEvento, EventoAnimal.Tipo.TRASLADO, fecha, null,
                        datos, obs, null), u);
            } catch (ResponseStatusException e) {
                // Se anula todo: el mensaje dice qué animal lo impidió.
                throw new ResponseStatusException(e.getStatusCode(), a.getIdentificacion() + ": " + e.getReason());
            }
            registrados++;
            if (numeroGuia == null) {
                numeroGuia = eventos.findFirstByClienteIdAndId(u.clienteId(), idEvento)
                        .map(e -> e.dato(GuiasDeVenta.DATO_NUMERO)).orElse(null);
            }
            movidos.add(AnimalRef.de(a));
        }
        return new TrasladoResultado(r.id(), r.destinoId(), registrados, ids.size() - registrados, numeroGuia, movidos);
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
