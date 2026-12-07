package com.tuempresa.agro.recursos;

import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.recursos.RecursosDtos.AnulacionRequest;
import com.tuempresa.agro.recursos.RecursosDtos.EstadoFuenteRequest;
import com.tuempresa.agro.recursos.RecursosDtos.FuenteAguaRequest;
import com.tuempresa.agro.recursos.RecursosDtos.HistorialFuente;
import com.tuempresa.agro.recursos.RecursosDtos.MovimientoRequest;
import com.tuempresa.agro.recursos.RecursosDtos.PanelPastoreo;
import com.tuempresa.agro.recursos.RecursosDtos.PotreroDetalle;
import com.tuempresa.agro.recursos.RecursosDtos.PotreroRequest;

/** Potreros, agua y pastoreo. Toda escritura devuelve el panel de la finca recalculado. */
@RestController
@RequestMapping("/api")
public class RecursosController {

    private final RecursosService recursos;

    public RecursosController(RecursosService recursos) {
        this.recursos = recursos;
    }

    @GetMapping("/establecimientos/{establecimientoId}/pastoreo")
    public PanelPastoreo panel(@PathVariable UUID establecimientoId) {
        return recursos.panel(establecimientoId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/potreros")
    @ResponseStatus(HttpStatus.CREATED)
    public PanelPastoreo crearPotrero(@PathVariable UUID establecimientoId, @Valid @RequestBody PotreroRequest req) {
        return recursos.crearPotrero(establecimientoId, req);
    }

    @GetMapping("/potreros/{potreroId}")
    public PotreroDetalle detalle(@PathVariable UUID potreroId) {
        return recursos.detalle(potreroId);
    }

    @PutMapping("/potreros/{potreroId}")
    public PanelPastoreo editarPotrero(@PathVariable UUID potreroId, @Valid @RequestBody PotreroRequest req) {
        return recursos.editarPotrero(potreroId, req);
    }

    @PostMapping("/establecimientos/{establecimientoId}/fuentes-agua")
    @ResponseStatus(HttpStatus.CREATED)
    public PanelPastoreo crearFuente(@PathVariable UUID establecimientoId, @Valid @RequestBody FuenteAguaRequest req) {
        return recursos.crearFuente(establecimientoId, req);
    }

    @PutMapping("/fuentes-agua/{fuenteId}/estado")
    public PanelPastoreo estadoFuente(@PathVariable UUID fuenteId, @Valid @RequestBody EstadoFuenteRequest req) {
        return recursos.cambiarEstadoFuente(fuenteId, req);
    }

    @GetMapping("/fuentes-agua/{fuenteId}/historial")
    public HistorialFuente historialFuente(@PathVariable UUID fuenteId) {
        return recursos.historialFuente(fuenteId);
    }

    /** Mover un rodeo de potrero (o sacarlo). Con el mismo id, un reintento no duplica. */
    @PostMapping("/establecimientos/{establecimientoId}/pastoreo/movimientos")
    @ResponseStatus(HttpStatus.CREATED)
    public PanelPastoreo mover(@PathVariable UUID establecimientoId, @Valid @RequestBody MovimientoRequest req) {
        return recursos.mover(establecimientoId, req);
    }

    @PostMapping("/pastoreo/{registroId}/anular")
    public PanelPastoreo anular(@PathVariable UUID registroId, @Valid @RequestBody(required = false) AnulacionRequest req) {
        return recursos.anular(registroId, req == null ? null : req.motivo());
    }
}
