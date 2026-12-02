package com.tuempresa.agro.config;

import java.time.Duration;
import java.util.List;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "agro")
public record AgroProperties(Jwt jwt, Cors cors) {

    public record Jwt(String secreto, Duration expiracion, String emisor) {
    }

    public record Cors(List<String> origenes) {
    }
}
