package com.tuempresa.agro.tenant;

import java.util.UUID;

import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;

import com.tuempresa.agro.config.SecurityConfig;
import com.tuempresa.agro.config.TenantContext;

/** Datos del usuario autenticado, leídos del JWT del request en curso. */
public record UsuarioActual(UUID id, UUID clienteId, Usuario.Rol rol) {

    public static UsuarioActual requerido() {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (!(auth instanceof JwtAuthenticationToken jwt)) {
            throw new IllegalStateException("No hay usuario autenticado");
        }
        var t = jwt.getToken();
        return new UsuarioActual(
                UUID.fromString(t.getSubject()),
                UUID.fromString(t.getClaimAsString(TenantContext.CLAIM_CLIENTE)),
                Usuario.Rol.valueOf(t.getClaimAsString(SecurityConfig.CLAIM_ROL)));
    }

    public boolean puedeEscribir() {
        return rol != Usuario.Rol.CONSULTA;
    }

    /** ADMIN o GERENTE: ven montos de gestión (finanzas, alquileres, facturas). */
    public boolean gestiona() {
        return rol == Usuario.Rol.ADMIN || rol == Usuario.Rol.GERENTE;
    }
}
