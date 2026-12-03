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

import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalDetalle;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalResumen;
import com.tuempresa.agro.produccion.ProduccionDtos.EspecieDto;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.RazaDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoRequest;

@RestController
@RequestMapping("/api")
public class ProduccionController {

    private final AnimalService animales;
    private final CatalogoProduccionService catalogo;
    private final IndicadoresPesoService indicadores;

    public ProduccionController(AnimalService animales, CatalogoProduccionService catalogo,
                                IndicadoresPesoService indicadores) {
        this.animales = animales;
        this.catalogo = catalogo;
        this.indicadores = indicadores;
    }

    // ---- Catálogos ----
    @GetMapping("/especies")
    public List<EspecieDto> especies() {
        return catalogo.especies();
    }

    @GetMapping("/razas")
    public List<RazaDto> razas(@RequestParam(defaultValue = "1") Short especieId) {
        return catalogo.razas(especieId);
    }

    // ---- Rodeos ----
    @GetMapping("/establecimientos/{establecimientoId}/rodeos")
    public List<RodeoDto> rodeos(@PathVariable UUID establecimientoId) {
        return catalogo.rodeos(establecimientoId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/rodeos")
    @ResponseStatus(HttpStatus.CREATED)
    public RodeoDto crearRodeo(@PathVariable UUID establecimientoId, @Valid @RequestBody RodeoRequest req) {
        return catalogo.crearRodeo(establecimientoId, req);
    }

    // ---- Indicadores ----
    @GetMapping("/establecimientos/{establecimientoId}/indicadores/peso")
    public IndicadoresPesoService.IndicadoresPeso indicadoresPeso(
            @PathVariable UUID establecimientoId,
            @RequestParam(defaultValue = "MES") Periodo periodo,
            @RequestParam(required = false) UUID rodeoId,
            @RequestParam(required = false) CategoriaBovina categoria) {
        return indicadores.calcular(establecimientoId, periodo, rodeoId, categoria);
    }

    // ---- Animales ----
    @GetMapping("/establecimientos/{establecimientoId}/animales")
    public List<AnimalResumen> animales(@PathVariable UUID establecimientoId,
                                        @RequestParam(defaultValue = "false") boolean incluirBajas) {
        return animales.listar(establecimientoId, incluirBajas);
    }

    @PostMapping("/establecimientos/{establecimientoId}/animales")
    @ResponseStatus(HttpStatus.CREATED)
    public AnimalDetalle crearAnimal(@PathVariable UUID establecimientoId, @Valid @RequestBody AnimalRequest req) {
        return animales.crear(establecimientoId, req);
    }

    @GetMapping("/animales/{animalId}")
    public AnimalDetalle animal(@PathVariable UUID animalId) {
        return animales.detalle(animalId);
    }

    /** Devuelve la ficha completa ya recalculada, para que la app la pinte sin otra llamada. */
    @PostMapping("/animales/{animalId}/eventos")
    @ResponseStatus(HttpStatus.CREATED)
    public AnimalDetalle registrarEvento(@PathVariable UUID animalId, @Valid @RequestBody EventoRequest req) {
        return animales.registrarEvento(animalId, req);
    }
}
