package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.produccion.LoteDtos.DivisionLoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.EventoLoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.LoteDetalle;
import com.tuempresa.agro.produccion.LoteDtos.LoteRequest;
import com.tuempresa.agro.produccion.LoteDtos.LoteResumen;

@RestController
@RequestMapping("/api")
public class LoteController {

    private final LoteService lotes;

    public LoteController(LoteService lotes) {
        this.lotes = lotes;
    }

    @GetMapping("/establecimientos/{establecimientoId}/lotes")
    public List<LoteResumen> listar(@PathVariable UUID establecimientoId,
                                    @RequestParam(defaultValue = "false") boolean incluirCerrados) {
        return lotes.listar(establecimientoId, incluirCerrados);
    }

    @PostMapping("/establecimientos/{establecimientoId}/lotes")
    @ResponseStatus(HttpStatus.CREATED)
    public LoteDetalle crear(@PathVariable UUID establecimientoId, @Valid @RequestBody LoteRequest req) {
        return lotes.crear(establecimientoId, req);
    }

    @GetMapping("/lotes/{loteId}")
    public LoteDetalle detalle(@PathVariable UUID loteId) {
        return lotes.detalle(loteId);
    }

    /** Devuelve el lote recalculado. Con el mismo id, un reintento no duplica. */
    @PostMapping("/lotes/{loteId}/eventos")
    @ResponseStatus(HttpStatus.CREATED)
    public LoteDetalle registrarEvento(@PathVariable UUID loteId, @Valid @RequestBody EventoLoteRequest req) {
        return lotes.registrarEvento(loteId, req);
    }

    /** Parte del lote pasa a un lote nuevo (en esta finca o en otra propia). Devuelve el lote nuevo. */
    @PostMapping("/lotes/{loteId}/division")
    @ResponseStatus(HttpStatus.CREATED)
    public LoteDetalle partir(@PathVariable UUID loteId, @Valid @RequestBody DivisionLoteRequest req) {
        return lotes.partir(loteId, req);
    }
}
