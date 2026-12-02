package com.tuempresa.agro.config;

import java.util.Optional;
import java.util.UUID;
import java.util.function.Supplier;

import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;

/**
 * Resuelve el cliente (tenant) activo del hilo actual.
 *
 * <p>Fuente normal: el claim {@code cid} del JWT autenticado. Para flujos sin
 * usuario autenticado (p. ej. el registro de un cliente nuevo) se puede fijar
 * explícitamente con {@link #ejecutarComo(UUID, Supplier)}.
 */
public final class TenantContext {

    public static final String CLAIM_CLIENTE = "cid";

    private static final ThreadLocal<UUID> EXPLICITO = new ThreadLocal<>();

    private TenantContext() {
    }

    public static Optional<UUID> clienteActual() {
        UUID explicito = EXPLICITO.get();
        if (explicito != null) {
            return Optional.of(explicito);
        }
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth instanceof JwtAuthenticationToken jwt) {
            String cid = jwt.getToken().getClaimAsString(CLAIM_CLIENTE);
            if (cid != null) {
                return Optional.of(UUID.fromString(cid));
            }
        }
        return Optional.empty();
    }

    public static UUID clienteRequerido() {
        return clienteActual().orElseThrow(() -> new IllegalStateException("No hay cliente (tenant) activo"));
    }

    /** Ejecuta {@code accion} con el cliente indicado como tenant activo. */
    public static <T> T ejecutarComo(UUID clienteId, Supplier<T> accion) {
        UUID previo = EXPLICITO.get();
        EXPLICITO.set(clienteId);
        try {
            return accion.get();
        } finally {
            if (previo == null) {
                EXPLICITO.remove();
            } else {
                EXPLICITO.set(previo);
            }
        }
    }
}
