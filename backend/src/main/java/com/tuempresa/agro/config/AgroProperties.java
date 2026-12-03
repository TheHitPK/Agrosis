package com.tuempresa.agro.config;

import java.time.Duration;
import java.util.List;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "agro")
public record AgroProperties(Jwt jwt, Cors cors, Archivos archivos, Qr qr) {

    public record Jwt(String secreto, Duration expiracion, String emisor) {
    }

    public record Cors(List<String> origenes) {
    }

    /** Carpeta del almacén local de archivos (fotos, facturas). */
    public record Archivos(String directorio) {
    }

    /** Base de la URL que va dentro del QR del arete: {@code <urlBase>/#/a/<qrToken>}. */
    public record Qr(String urlBase) {
    }
}
