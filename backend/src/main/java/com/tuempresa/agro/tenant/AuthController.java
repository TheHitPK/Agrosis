package com.tuempresa.agro.tenant;

import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.tenant.AuthDtos.CambioClaveRequest;
import com.tuempresa.agro.tenant.AuthDtos.LoginRequest;
import com.tuempresa.agro.tenant.AuthDtos.Perfil;
import com.tuempresa.agro.tenant.AuthDtos.RegistroRequest;
import com.tuempresa.agro.tenant.AuthDtos.Sesion;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final AuthService auth;

    public AuthController(AuthService auth) {
        this.auth = auth;
    }

    @PostMapping("/login")
    public Sesion login(@Valid @RequestBody LoginRequest req) {
        return auth.login(req);
    }

    @PostMapping("/registro")
    @ResponseStatus(HttpStatus.CREATED)
    public Sesion registro(@Valid @RequestBody RegistroRequest req) {
        return auth.registrar(req);
    }

    @PostMapping("/clave")
    public Sesion cambiarClave(@AuthenticationPrincipal Jwt jwt, @Valid @RequestBody CambioClaveRequest req) {
        return auth.cambiarClave(UUID.fromString(jwt.getSubject()), req);
    }

    @GetMapping("/yo")
    public Perfil yo(@AuthenticationPrincipal Jwt jwt) {
        return auth.perfil(UUID.fromString(jwt.getSubject()));
    }

    /** Ajustes de la cuenta: solo el ADMIN. */
    @PutMapping("/ajustes")
    @PreAuthorize("hasRole('ADMIN')")
    public Perfil ajustes(@AuthenticationPrincipal Jwt jwt, @RequestBody AuthDtos.AjustesCuenta req) {
        return auth.cambiarAjustes(UUID.fromString(jwt.getSubject()), req);
    }
}
