package com.tuempresa.agro.reportes;

import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.reportes.EconomiaDtos.CostoInicialRequest;
import com.tuempresa.agro.reportes.EconomiaDtos.EconomiaAnimal;
import com.tuempresa.agro.reportes.EconomiaDtos.EconomiaHato;
import com.tuempresa.agro.reportes.EconomiaDtos.PrecioKg;
import com.tuempresa.agro.reportes.EconomiaDtos.PreciosRequest;
import com.tuempresa.agro.tenant.UsuarioActual;

/** Costo y ganancia por animal. Es información financiera: solo ADMIN y GERENTE. */
@RestController
@RequestMapping("/api")
@PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
public class EconomiaController {

    private final EconomiaAnimalService economia;

    public EconomiaController(EconomiaAnimalService economia) {
        this.economia = economia;
    }

    @GetMapping("/establecimientos/{establecimientoId}/economia")
    public EconomiaHato hato(@PathVariable UUID establecimientoId) {
        return economia.hato(establecimientoId);
    }

    @GetMapping("/animales/{animalId}/economia")
    public EconomiaAnimal animal(@PathVariable UUID animalId) {
        return economia.animal(animalId);
    }

    @PutMapping("/animales/{animalId}/costo-inicial")
    public EconomiaAnimal costoInicial(@PathVariable UUID animalId, @Valid @RequestBody CostoInicialRequest r) {
        return economia.fijarCostoInicial(animalId, r);
    }

    @GetMapping("/precios-referencia")
    public List<PrecioKg> precios() {
        return economia.precios(UsuarioActual.requerido().clienteId());
    }

    @PutMapping("/precios-referencia")
    public List<PrecioKg> guardarPrecios(@Valid @RequestBody PreciosRequest r) {
        return economia.guardarPrecios(r.precios());
    }
}
