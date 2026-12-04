package com.tuempresa.agro.config;

import java.time.Duration;
import java.util.List;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "agro")
public record AgroProperties(Jwt jwt, Cors cors, Archivos archivos, Qr qr, Ia ia) {

    /** Servicio de IA (Python): dirección interna y tiempo máximo de respuesta. */
    public record Ia(String url, Duration espera) {
    }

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
