package com.tuempresa.agro.establecimiento;

import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.config.SecurityConfig;
import com.tuempresa.agro.tenant.Usuario;

@RestController
@RequestMapping("/api")
public class EstablecimientoController {

    private final EstablecimientoService service;

    public EstablecimientoController(EstablecimientoService service) {
        this.service = service;
    }

    @GetMapping("/establecimientos")
    public List<EstablecimientoService.Response> listar(@AuthenticationPrincipal Jwt jwt) {
        return service.listar(UUID.fromString(jwt.getSubject()),
                Usuario.Rol.valueOf(jwt.getClaimAsString(SecurityConfig.CLAIM_ROL)));
    }

    @PostMapping("/establecimientos")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
    public EstablecimientoService.Response crear(@Valid @RequestBody EstablecimientoService.Request req) {
        return service.crear(req);
    }

    @GetMapping("/tipos-bioma")
    public List<EstablecimientoService.BiomaInfo> tiposBioma() {
        return service.tiposBioma();
    }
}
