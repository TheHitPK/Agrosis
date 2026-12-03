package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.archivos.Archivo;
import com.tuempresa.agro.archivos.ArchivoService;
import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalDetalle;
import com.tuempresa.agro.produccion.ProduccionDtos.EtiquetaQr;
import com.tuempresa.agro.tenant.UsuarioActual;

/** Cómo se reconoce un animal en el campo: su foto con el arete y el QR del arete. */
@Service
public class IdentificacionAnimalService {

    private final AnimalService fichas;
    private final AnimalRepository animales;
    private final RodeoRepository rodeos;
    private final ArchivoService archivos;
    private final AccesoEstablecimiento acceso;

    public IdentificacionAnimalService(AnimalService fichas, AnimalRepository animales, RodeoRepository rodeos,
                                       ArchivoService archivos, AccesoEstablecimiento acceso) {
        this.fichas = fichas;
        this.animales = animales;
        this.rodeos = rodeos;
        this.archivos = archivos;
        this.acceso = acceso;
    }

    @Transactional
    public AnimalDetalle cambiarFoto(UUID animalId, byte[] foto) {
        Animal a = buscar(animalId);
        UsuarioActual u = acceso.verificarEscritura(a.getEstablecimientoId());
        Archivo archivo = archivos.guardarImagen(u, a.getEstablecimientoId(), Archivo.Proposito.FOTO_ANIMAL, foto);
        a.cambiarFoto(archivo.getId());
        return fichas.armarDetalle(a);
    }

    /** Lo que hace el lector de QR: del token del arete a la ficha. Solo dentro del mismo cliente. */
    @Transactional(readOnly = true)
    public AnimalDetalle porQr(UUID qrToken) {
        Animal a = animales.findByClienteIdAndQrToken(TenantContext.clienteRequerido(), qrToken)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND,
                        "Este QR no es de un animal de tu cuenta"));
        acceso.verificarLectura(a.getEstablecimientoId());
        return fichas.armarDetalle(a);
    }

    /** Datos para imprimir la hoja de etiquetas (activos, opcionalmente de un rodeo). */
    @Transactional(readOnly = true)
    public List<EtiquetaQr> etiquetas(UUID establecimientoId, UUID rodeoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        List<Animal> lista = rodeoId == null
                ? animales.findByClienteIdAndEstablecimientoIdAndEstadoOrderByIdentificacion(
                        u.clienteId(), establecimientoId, Animal.Estado.ACTIVO)
                : animales.findByClienteIdAndEstablecimientoIdAndRodeoIdAndEstado(
                        u.clienteId(), establecimientoId, rodeoId, Animal.Estado.ACTIVO);
        Map<UUID, Rodeo> porId = rodeos.findByClienteIdAndEstablecimientoIdOrderByNombre(u.clienteId(),
                establecimientoId).stream().collect(Collectors.toMap(Rodeo::getId, Function.identity()));
        return lista.stream()
                .sorted(java.util.Comparator.comparing(Animal::getIdentificacion, String.CASE_INSENSITIVE_ORDER))
                .map(a -> new EtiquetaQr(a.getId(), a.getIdentificacion(), a.getNombre(), a.getSexo(),
                        porId.containsKey(a.getRodeoId()) ? porId.get(a.getRodeoId()).getNombre() : null,
                        fichas.urlQr(a)))
                .toList();
    }

    private Animal buscar(UUID animalId) {
        return animales.findByIdAndClienteId(animalId, TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Animal no encontrado"));
    }
}
