package com.tuempresa.agro.sanidad;

import java.io.IOException;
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
import org.springframework.web.multipart.MultipartFile;

import com.tuempresa.agro.sanidad.GuiasDtos.AnularRequest;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaDetalle;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaRequest;
import com.tuempresa.agro.sanidad.GuiasDtos.GuiaResumen;

/** Guías de movilización (SIGMAV): lectura según acceso a la finca; alta y cambios con escritura. */
@RestController
@RequestMapping("/api")
public class GuiasController {

    private final GuiaService guias;

    public GuiasController(GuiaService guias) {
        this.guias = guias;
    }

    @GetMapping("/establecimientos/{establecimientoId}/guias")
    public List<GuiaResumen> listar(@PathVariable UUID establecimientoId,
                                    @RequestParam(defaultValue = "false") boolean incluirAnuladas,
                                    @RequestParam(required = false) UUID animalId,
                                    @RequestParam(required = false) UUID loteId) {
        return guias.listar(establecimientoId, incluirAnuladas, animalId, loteId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/guias")
    @ResponseStatus(HttpStatus.CREATED)
    public GuiaDetalle crear(@PathVariable UUID establecimientoId, @Valid @RequestBody GuiaRequest req) {
        return guias.crear(establecimientoId, req);
    }

    @GetMapping("/guias/{guiaId}")
    public GuiaDetalle detalle(@PathVariable UUID guiaId) {
        return guias.detalle(guiaId);
    }

    @PostMapping("/guias/{guiaId}/anular")
    public GuiaDetalle anular(@PathVariable UUID guiaId, @Valid @RequestBody AnularRequest req) {
        return guias.anular(guiaId, req.motivo());
    }

    @PostMapping("/guias/{guiaId}/documento")
    public GuiaDetalle adjuntarDocumento(@PathVariable UUID guiaId, @RequestParam("archivo") MultipartFile archivo)
            throws IOException {
        return guias.adjuntarDocumento(guiaId, archivo.getBytes());
    }
}
