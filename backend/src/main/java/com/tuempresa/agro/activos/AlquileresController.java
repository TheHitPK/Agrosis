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

import com.tuempresa.agro.activos.ActivosDtos.AlquilerDetalle;
import com.tuempresa.agro.activos.ActivosDtos.AlquilerRequest;
import com.tuempresa.agro.activos.ActivosDtos.AnulacionRequest;
import com.tuempresa.agro.activos.ActivosDtos.FinRequest;
import com.tuempresa.agro.activos.ActivosDtos.MovimientoRequest;
import com.tuempresa.agro.activos.ActivosDtos.PanelAlquileres;

/** Alquileres tomados y dados. Son montos de gestión: solo ADMIN y GERENTE (como finanzas). */
@RestController
@RequestMapping("/api")
@PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
public class AlquileresController {

    private final AlquilerService alquileres;

    public AlquileresController(AlquilerService alquileres) {
        this.alquileres = alquileres;
    }

    @GetMapping("/establecimientos/{establecimientoId}/alquileres")
    public PanelAlquileres panel(@PathVariable UUID establecimientoId) {
        return alquileres.panel(establecimientoId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/alquileres")
    @ResponseStatus(HttpStatus.CREATED)
    public AlquilerDetalle crear(@PathVariable UUID establecimientoId, @Valid @RequestBody AlquilerRequest req) {
        return alquileres.crear(establecimientoId, req);
    }

    @GetMapping("/alquileres/{alquilerId}")
    public AlquilerDetalle detalle(@PathVariable UUID alquilerId) {
        return alquileres.detalle(alquilerId);
    }

    @PutMapping("/alquileres/{alquilerId}/fin")
    public AlquilerDetalle terminar(@PathVariable UUID alquilerId, @Valid @RequestBody FinRequest req) {
        return alquileres.terminar(alquilerId, req.fin());
    }

    @PostMapping("/alquileres/{alquilerId}/anular")
    public AlquilerDetalle anular(@PathVariable UUID alquilerId, @Valid @RequestBody(required = false) AnulacionRequest req) {
        return alquileres.anular(alquilerId, req == null ? null : req.motivo());
    }

    /** Cargo (horas, hectáreas o extra) o pago. Con el mismo id, un reintento no duplica. */
    @PostMapping("/alquileres/{alquilerId}/movimientos")
    @ResponseStatus(HttpStatus.CREATED)
    public AlquilerDetalle movimiento(@PathVariable UUID alquilerId, @Valid @RequestBody MovimientoRequest req) {
        return alquileres.registrarMovimiento(alquilerId, req);
    }

    @PostMapping("/alquileres/movimientos/{movimientoId}/anular")
    public AlquilerDetalle anularMovimiento(@PathVariable UUID movimientoId,
                                            @Valid @RequestBody(required = false) AnulacionRequest req) {
        return alquileres.anularMovimiento(movimientoId, req == null ? null : req.motivo());
    }
}
