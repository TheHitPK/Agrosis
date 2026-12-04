package com.tuempresa.agro.tenant;

import java.time.Instant;
import java.util.UUID;

import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Service;

import com.tuempresa.agro.config.AgroProperties;
import com.tuempresa.agro.config.SecurityConfig;
import com.tuempresa.agro.config.TenantContext;

@Service
public class TokenService {

    public record TokenEmitido(String valor, Instant expiraEn) {
    }

    private final JwtEncoder encoder;
    private final AgroProperties.Jwt cfg;

    public TokenService(JwtEncoder encoder, AgroProperties props) {
        this.encoder = encoder;
        this.cfg = props.jwt();
    }

    public TokenEmitido emitir(UUID usuarioId, UUID clienteId, Usuario.Rol rol, int versionSesion) {
        Instant ahora = Instant.now();
        Instant expira = ahora.plus(cfg.expiracion());
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer(cfg.emisor())
                .issuedAt(ahora)
                .expiresAt(expira)
                .subject(usuarioId.toString())
                .claim(TenantContext.CLAIM_CLIENTE, clienteId.toString())
                .claim(SecurityConfig.CLAIM_ROL, rol.name())
                .claim(SecurityConfig.CLAIM_VERSION, versionSesion)
                .build();
        JwsHeader header = JwsHeader.with(MacAlgorithm.HS256).build();
        String valor = encoder.encode(JwtEncoderParameters.from(header, claims)).getTokenValue();
        return new TokenEmitido(valor, expira);
    }
}
