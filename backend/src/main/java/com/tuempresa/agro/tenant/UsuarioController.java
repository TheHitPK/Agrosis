package com.tuempresa.agro.tenant;

import java.util.List;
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

import com.tuempresa.agro.tenant.UsuarioService.CambioUsuarioRequest;
import com.tuempresa.agro.tenant.UsuarioService.ConClave;
import com.tuempresa.agro.tenant.UsuarioService.NuevoUsuarioRequest;
import com.tuempresa.agro.tenant.UsuarioService.UsuarioDto;

/** Gestión de usuarios: solo el administrador de la cuenta. */
@RestController
@RequestMapping("/api/usuarios")
@PreAuthorize("hasRole('ADMIN')")
public class UsuarioController {

    private final UsuarioService servicio;

    public UsuarioController(UsuarioService servicio) {
        this.servicio = servicio;
    }

    @GetMapping
    public List<UsuarioDto> listar() {
        return servicio.listar();
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public ConClave invitar(@Valid @RequestBody NuevoUsuarioRequest req) {
        return servicio.invitar(req);
    }

    @PutMapping("/{id}")
    public UsuarioDto cambiar(@PathVariable UUID id, @Valid @RequestBody CambioUsuarioRequest req) {
        return servicio.cambiar(id, req);
    }

    @PostMapping("/{id}/clave-temporal")
    public ConClave restablecerClave(@PathVariable UUID id) {
        return servicio.restablecerClave(id);
    }
}
