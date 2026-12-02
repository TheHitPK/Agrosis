package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.produccion.ProduccionDtos.EspecieDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RazaDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoRequest;
import com.tuempresa.agro.tenant.UsuarioActual;

/** Especies, razas y rodeos. */
@Service
public class CatalogoProduccionService {

    private final AccesoEstablecimiento acceso;
    private final EspecieRepository especies;
    private final RazaRepository razas;
    private final RodeoRepository rodeos;

    public CatalogoProduccionService(AccesoEstablecimiento acceso, EspecieRepository especies, RazaRepository razas,
                                     RodeoRepository rodeos) {
        this.acceso = acceso;
        this.especies = especies;
        this.razas = razas;
        this.rodeos = rodeos;
    }

    @Transactional(readOnly = true)
    public List<EspecieDto> especies() {
        return especies.findAll().stream().map(EspecieDto::de).toList();
    }

    @Transactional(readOnly = true)
    public List<RazaDto> razas(Short especieId) {
        return razas.visibles(especieId, TenantContext.clienteRequerido()).stream().map(RazaDto::de).toList();
    }

    @Transactional(readOnly = true)
    public List<RodeoDto> rodeos(UUID establecimientoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);
        return rodeos.findByClienteIdAndEstablecimientoIdOrderByNombre(u.clienteId(), establecimientoId).stream()
                .filter(Rodeo::isActivo)
                .map(RodeoDto::de)
                .toList();
    }

    @Transactional
    public RodeoDto crearRodeo(UUID establecimientoId, RodeoRequest r) {
        UsuarioActual u = acceso.verificarEscritura(establecimientoId);
        if (!u.rol().veTodosLosEstablecimientos()) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Solo administradores y gerentes crean rodeos");
        }
        short especieId = r.especieId() != null ? r.especieId() : Especie.BOVINO;
        if (!especies.existsById(especieId)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Especie inexistente");
        }
        boolean repetido = rodeos.findByClienteIdAndEstablecimientoIdOrderByNombre(u.clienteId(), establecimientoId)
                .stream().anyMatch(x -> x.getNombre().equalsIgnoreCase(r.nombre().trim()));
        if (repetido) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe un rodeo con ese nombre");
        }
        return RodeoDto.de(rodeos.save(
                new Rodeo(u.clienteId(), establecimientoId, especieId, r.nombre().trim(), r.proposito())));
    }
}
