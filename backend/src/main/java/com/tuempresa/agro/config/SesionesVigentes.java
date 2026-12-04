package com.tuempresa.agro.config;

import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.oauth2.core.OAuth2Error;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidatorResult;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Component;

/**
 * Rechaza los tokens de usuarios desactivados o cuya versión de sesión cambió
 * (rol nuevo, clave nueva). Sin esto un token robado o de un empleado despedido
 * valdría hasta que venciera (12 h).
 *
 * <p>El estado se guarda en memoria unos segundos para no consultar la BD en cada
 * request; los cambios hechos en esta instancia lo borran al momento
 * ({@link #olvidar}). En otras instancias, como mucho tarda {@link #VIGENCIA}.
 */
@Component
public class SesionesVigentes implements OAuth2TokenValidator<Jwt> {

    static final Duration VIGENCIA = Duration.ofSeconds(30);

    private static final OAuth2Error REVOCADA =
            new OAuth2Error("invalid_token", "La sesión ya no es válida. Inicia sesión de nuevo.", null);

    record Estado(boolean vigente, int versionSesion) {
    }

    private record Entrada(Optional<Estado> estado, long leidoEn) {
    }

    private final JdbcClient jdbc;
    private final Map<UUID, Entrada> cache = new ConcurrentHashMap<>();

    public SesionesVigentes(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public OAuth2TokenValidatorResult validate(Jwt token) {
        Object ver = token.getClaims().get(SecurityConfig.CLAIM_VERSION);
        UUID usuario;
        try {
            usuario = UUID.fromString(token.getSubject());
        } catch (RuntimeException e) {
            return OAuth2TokenValidatorResult.failure(REVOCADA);
        }
        if (!(ver instanceof Number version)) {
            return OAuth2TokenValidatorResult.failure(REVOCADA);
        }
        Optional<Estado> estado = estado(usuario);
        boolean ok = estado.isPresent() && estado.get().vigente() && estado.get().versionSesion() == version.intValue();
        return ok ? OAuth2TokenValidatorResult.success() : OAuth2TokenValidatorResult.failure(REVOCADA);
    }

    /** Llamar después de cambiar rol, estado o clave de un usuario. */
    public void olvidar(UUID usuarioId) {
        cache.remove(usuarioId);
    }

    private Optional<Estado> estado(UUID usuario) {
        long ahora = System.nanoTime();
        Entrada e = cache.get(usuario);
        if (e != null && ahora - e.leidoEn() < VIGENCIA.toNanos()) {
            return e.estado();
        }
        Optional<Estado> leido = jdbc.sql("SELECT * FROM auth_estado_sesion(?)")
                .param(usuario)
                .query(Estado.class)
                .optional();
        cache.put(usuario, new Entrada(leido, ahora));
        return leido;
    }
}
