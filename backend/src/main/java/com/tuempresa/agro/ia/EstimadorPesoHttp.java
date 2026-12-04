package com.tuempresa.agro.ia;

import java.net.http.HttpClient;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.web.client.HttpStatusCodeException;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.AgroProperties;

/** Habla con el servicio de IA por HTTP ({@code POST <agro.ia.url>/peso/foto}). */
@Component
public class EstimadorPesoHttp implements EstimadorPesoFoto {

    private static final Logger log = LoggerFactory.getLogger(EstimadorPesoHttp.class);

    private final RestClient http;

    public EstimadorPesoHttp(AgroProperties props) {
        var ia = props.ia();
        // HTTP/1.1: el cliente de Java intenta subir a HTTP/2 (h2c) y uvicorn rechaza esa
        // negociación, con lo que el cuerpo de la foto llega vacío.
        var fabrica = new JdkClientHttpRequestFactory(HttpClient.newBuilder()
                .version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(java.time.Duration.ofSeconds(5))
                .build());
        fabrica.setReadTimeout(ia.espera());
        this.http = RestClient.builder().baseUrl(ia.url()).requestFactory(fabrica).build();
    }

    @Override
    public MedicionFoto medir(byte[] foto, String nombreArchivo) {
        var partes = new LinkedMultiValueMap<String, Object>();
        partes.add("foto", new ByteArrayResource(foto) {
            @Override
            public String getFilename() {
                return nombreArchivo == null || nombreArchivo.isBlank() ? "foto.jpg" : nombreArchivo;
            }
        });
        try {
            return http.post().uri("/peso/foto")
                    .contentType(MediaType.MULTIPART_FORM_DATA)
                    .body(partes)
                    .retrieve()
                    .body(MedicionFoto.class);
        } catch (HttpStatusCodeException e) {
            if (e.getStatusCode().is4xxClientError()) {
                // La foto no sirve: el servicio explica por qué (sin tarjeta, sin animal…).
                throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, detalle(e));
            }
            log.warn("El servicio de IA respondió {}", e.getStatusCode());
            throw noDisponible();
        } catch (ResourceAccessException e) {
            log.warn("No se pudo contactar al servicio de IA: {}", e.getMessage());
            throw noDisponible();
        }
    }

    private static String detalle(HttpStatusCodeException e) {
        try {
            Object d = e.getResponseBodyAs(Map.class).get("detail");
            if (d instanceof String s && !s.isBlank()) {
                return s;
            }
        } catch (RuntimeException ignorada) {
            // cuerpo no JSON
        }
        return "La foto no sirve para estimar el peso";
    }

    private static ResponseStatusException noDisponible() {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                "El servicio de estimación por foto no está disponible. Intenta más tarde.");
    }
}
