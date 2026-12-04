package com.tuempresa.agro.ia;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicReference;

import com.sun.net.httpserver.HttpServer;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.AgroProperties;

/** El adaptador contra un servidor HTTP real (no el falso de los tests de integración). */
class EstimadorPesoHttpTest {

    HttpServer servidor;

    @AfterEach
    void parar() {
        if (servidor != null) {
            servidor.stop(0);
        }
    }

    @Test
    void mandaLaFotoComoMultipartYLeeLaMedicion() throws IOException {
        var recibido = new AtomicReference<String>();
        var version = new AtomicReference<String>();
        iniciar(200, """
                {"pesoKg": 512.4, "largoCm": 160.0, "profundidadCm": 72.0, "perimetroCm": 190.8,
                 "altoCm": 131.0, "avisos": ["ojo"], "modelo": "m1", "vistaPrevia": "AAAA"}
                """, recibido, version);

        var m = estimador().medir("FOTO-BYTES".getBytes(StandardCharsets.UTF_8), "lado.jpg");

        assertThat(m.pesoKg()).isEqualByComparingTo("512.4");
        assertThat(m.avisos()).containsExactly("ojo");
        assertThat(recibido.get()).contains("name=\"foto\"").contains("filename=\"lado.jpg\"").contains("FOTO-BYTES");
        assertThat(version.get()).isEqualTo("HTTP/1.1");
    }

    @Test
    void laFotoQueNoSirveDevuelve422ConElMotivo() throws IOException {
        iniciar(422, "{\"detail\": \"No se encontró la tarjeta de referencia.\"}", null, null);
        assertThatThrownBy(() -> estimador().medir(new byte[] {1}, "x.jpg"))
                .isInstanceOfSatisfying(ResponseStatusException.class, e -> {
                    assertThat(e.getStatusCode()).isEqualTo(HttpStatus.UNPROCESSABLE_CONTENT);
                    assertThat(e.getReason()).isEqualTo("No se encontró la tarjeta de referencia.");
                });
    }

    @Test
    void sinServicioDevuelve503() {
        var props = props("http://127.0.0.1:1");
        assertThatThrownBy(() -> new EstimadorPesoHttp(props).medir(new byte[] {1}, "x.jpg"))
                .isInstanceOfSatisfying(ResponseStatusException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.SERVICE_UNAVAILABLE));
    }

    private void iniciar(int estado, String json, AtomicReference<String> cuerpo, AtomicReference<String> version)
            throws IOException {
        servidor = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        servidor.createContext("/peso/foto", ex -> {
            byte[] entrada = ex.getRequestBody().readAllBytes();
            if (cuerpo != null) {
                cuerpo.set(new String(entrada, StandardCharsets.UTF_8));
                version.set(ex.getProtocol());
            }
            byte[] salida = json.getBytes(StandardCharsets.UTF_8);
            ex.getResponseHeaders().add("Content-Type", "application/json");
            ex.sendResponseHeaders(estado, salida.length);
            ex.getResponseBody().write(salida);
            ex.close();
        });
        servidor.start();
    }

    private EstimadorPesoHttp estimador() {
        return new EstimadorPesoHttp(props("http://127.0.0.1:" + servidor.getAddress().getPort()));
    }

    private static AgroProperties props(String url) {
        return new AgroProperties(null, null, null, null, new AgroProperties.Ia(url, Duration.ofSeconds(5)));
    }
}
