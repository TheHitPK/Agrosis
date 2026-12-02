package com.tuempresa.agro.establecimiento;

import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.tenant.UsuarioActual;
import com.tuempresa.agro.tenant.UsuarioEstablecimiento;
import com.tuempresa.agro.tenant.UsuarioEstablecimientoRepository;

/**
 * Autorización por establecimiento, común a todos los módulos de campo:
 * ADMIN/GERENTE acceden a todos los del cliente; OPERADOR/CONSULTA solo a los
 * asignados; CONSULTA nunca escribe. Un establecimiento ajeno o no asignado
 * responde 404 (no se revela su existencia).
 */
@Component
public class AccesoEstablecimiento {

    private final EstablecimientoRepository establecimientos;
    private final UsuarioEstablecimientoRepository asignaciones;

    public AccesoEstablecimiento(EstablecimientoRepository establecimientos,
                                 UsuarioEstablecimientoRepository asignaciones) {
        this.establecimientos = establecimientos;
        this.asignaciones = asignaciones;
    }

    @Transactional(readOnly = true, propagation = Propagation.SUPPORTS)
    public UsuarioActual verificarLectura(UUID establecimientoId) {
        UsuarioActual u = UsuarioActual.requerido();
        boolean existe = establecimientos.existsByIdAndClienteId(establecimientoId, u.clienteId());
        boolean asignado = u.rol().veTodosLosEstablecimientos()
                || asignaciones.existsById(new UsuarioEstablecimiento.Id(u.id(), establecimientoId));
        if (!existe || !asignado) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Establecimiento no encontrado");
        }
        return u;
    }

    @Transactional(readOnly = true, propagation = Propagation.SUPPORTS)
    public UsuarioActual verificarEscritura(UUID establecimientoId) {
        UsuarioActual u = verificarLectura(establecimientoId);
        if (!u.puedeEscribir()) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Tu rol es de solo consulta");
        }
        return u;
    }
}
