package com.tuempresa.agro.sanidad;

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

import com.tuempresa.agro.sanidad.SanidadDtos.Agenda;
import com.tuempresa.agro.sanidad.SanidadDtos.AplicacionRequest;
import com.tuempresa.agro.sanidad.SanidadDtos.AplicacionResultado;
import com.tuempresa.agro.sanidad.SanidadDtos.ProductoDto;
import com.tuempresa.agro.sanidad.SanidadDtos.ProductoRequest;

@RestController
@RequestMapping("/api")
public class SanidadController {

    private final SanidadService sanidad;

    public SanidadController(SanidadService sanidad) {
        this.sanidad = sanidad;
    }

    @GetMapping("/sanidad/productos")
    public List<ProductoDto> productos() {
        return sanidad.productos();
    }

    @PostMapping("/sanidad/productos")
    @ResponseStatus(HttpStatus.CREATED)
    public ProductoDto crearProducto(@Valid @RequestBody ProductoRequest req) {
        return sanidad.crearProducto(req);
    }

    /** Vacunación, desparasitación o tratamiento a uno o muchos animales. */
    @PostMapping("/establecimientos/{establecimientoId}/sanidad/aplicaciones")
    @ResponseStatus(HttpStatus.CREATED)
    public AplicacionResultado aplicar(@PathVariable UUID establecimientoId, @Valid @RequestBody AplicacionRequest req) {
        return sanidad.aplicar(establecimientoId, req);
    }

    @GetMapping("/establecimientos/{establecimientoId}/sanidad/agenda")
    public Agenda agenda(@PathVariable UUID establecimientoId, @RequestParam(defaultValue = "30") int dias) {
        return sanidad.agenda(establecimientoId, Math.clamp(dias, 1, 365));
    }
}
