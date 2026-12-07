package com.tuempresa.agro.activos;

import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.activos.ActivosDtos.ActivoDetalle;
import com.tuempresa.agro.activos.ActivosDtos.ActivoRequest;
import com.tuempresa.agro.activos.ActivosDtos.AnulacionRequest;
import com.tuempresa.agro.activos.ActivosDtos.PanelActivos;
import com.tuempresa.agro.activos.ActivosDtos.RegistroRequest;
import com.tuempresa.agro.activos.ActivosDtos.TrasladoActivoRequest;

/**
 * Maquinaria y equipos. Dar de alta o editar un activo (lleva su valor) es de
 * ADMIN/GERENTE; la bitácora la lleva cualquiera con escritura en la finca.
 */
@RestController
@RequestMapping("/api")
public class ActivosController {

    private final ActivoService activos;

    public ActivosController(ActivoService activos) {
        this.activos = activos;
    }

    @GetMapping("/establecimientos/{establecimientoId}/activos")
    public PanelActivos panel(@PathVariable UUID establecimientoId) {
        return activos.panel(establecimientoId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/activos")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
    public PanelActivos crear(@PathVariable UUID establecimientoId, @Valid @RequestBody ActivoRequest req) {
        return activos.crear(establecimientoId, req);
    }

    @GetMapping("/activos/{activoId}")
    public ActivoDetalle detalle(@PathVariable UUID activoId) {
        return activos.detalle(activoId);
    }

    @PutMapping("/activos/{activoId}")
    @PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
    public ActivoDetalle editar(@PathVariable UUID activoId, @Valid @RequestBody ActivoRequest req) {
        return activos.editar(activoId, req);
    }

    /** Traslado a otra finca propia: escritura en las dos. */
    @PostMapping("/activos/{activoId}/traslado")
    @PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
    public ActivoDetalle trasladar(@PathVariable UUID activoId, @Valid @RequestBody TrasladoActivoRequest req) {
        return activos.trasladar(activoId, req);
    }

    /** Uso, combustible, mantenimiento, falla o reparación. Con el mismo id, un reintento no duplica. */
    @PostMapping("/activos/{activoId}/registros")
    @ResponseStatus(HttpStatus.CREATED)
    public ActivoDetalle registrar(@PathVariable UUID activoId, @Valid @RequestBody RegistroRequest req) {
        return activos.registrar(activoId, req);
    }

    @PostMapping("/activos/registros/{registroId}/anular")
    public ActivoDetalle anular(@PathVariable UUID registroId, @Valid @RequestBody(required = false) AnulacionRequest req) {
        return activos.anular(registroId, req == null ? null : req.motivo());
    }
}
