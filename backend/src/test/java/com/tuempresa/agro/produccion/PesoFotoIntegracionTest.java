package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;
import com.tuempresa.agro.ia.EstimadorPesoFoto.MedicionFoto;

/** Peso estimado con foto: estimación, confirmación como pesada y calibración con báscula. */
class PesoFotoIntegracionTest extends IntegracionBase {

    String token;
    String finca;

    @BeforeEach
    void preparar() {
        token = tokenNuevoCliente("Hato Báscula");
        finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Báscula")).get("id");
        medicionIa = medicion(400);
    }

    @AfterEach
    void limpiar() {
        medicionIa = null;
    }

    @Test
    void estimaConfirmaYCalibraConLaBascula() throws IOException {
        String id = vaca("V-1");

        // Sin pesajes de báscula: la fórmula tal cual, ±20 %.
        Map<String, Object> e1 = estimar(token, id);
        assertThat(num(e1, "pesoKg")).isEqualByComparingTo("400");
        assertThat(num(e1, "pesoMinKg")).isEqualByComparingTo("320");
        assertThat(num(e1, "pesoMaxKg")).isEqualByComparingTo("480");
        assertThat(e1.get("paresCalibracion")).isEqualTo(0);
        assertThat(e1.get("vistaPrevia")).isEqualTo("AAAA");
        assertThat(e1.get("archivoId")).isNotNull();

        // El usuario lo confirma (redondeado): queda como pesada por foto con su rango.
        Map<String, Object> ficha = pesada(id, 405, Map.of("estimacionId", e1.get("id")));
        assertThat(num((Map<?, ?>) ficha.get("animal"), "pesoActualKg")).isEqualByComparingTo("405");
        Map<?, ?> datos = (Map<?, ?>) ultimaPesada(ficha).get("datos");
        assertThat(datos.get("metodo")).isEqualTo("FOTO");
        assertThat(new BigDecimal(datos.get("pesoMinKg").toString())).isEqualByComparingTo("320");

        // Ese mismo día se pesa en báscula: 440 kg. La siguiente foto se corrige ×1,1.
        pesada(id, 440, Map.of());
        Map<String, Object> e2 = estimar(token, id);
        assertThat(e2.get("paresCalibracion")).isEqualTo(1);
        assertThat(num(e2, "pesoKg")).isEqualByComparingTo("440");
        assertThat(num(e2, "pesoFormulaKg")).isEqualByComparingTo("400");
    }

    @Test
    void laPesadaPorFotoExigeUnaEstimacionDelMismoAnimal() throws IOException {
        String v1 = vaca("V-1");
        String v2 = vaca("V-2");
        Map<String, Object> e = estimar(token, v1);

        assertThat(postFallido(token, "/api/animales/" + v1 + "/eventos",
                Map.of("tipo", "PESADA", "pesoKg", 400, "datos", Map.of("metodo", "FOTO"))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(token, "/api/animales/" + v2 + "/eventos",
                Map.of("tipo", "PESADA", "pesoKg", 400, "datos", Map.of("estimacionId", e.get("id")))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(token, "/api/animales/" + v1 + "/eventos",
                Map.of("tipo", "PESADA", "pesoKg", 400, "datos", Map.of("metodo", "CINTA"))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void fotoQueNoSirveYOtroCliente() throws IOException {
        String id = vaca("V-1");
        medicionIa = null; // el servicio responde "no se encontró la tarjeta"
        assertThatThrownBy(() -> estimar(token, id))
                .isInstanceOfSatisfying(HttpClientErrorException.class, ex -> {
                    assertThat(ex.getStatusCode()).isEqualTo(HttpStatus.UNPROCESSABLE_CONTENT);
                    assertThat(ex.getResponseBodyAsString()).contains("tarjeta");
                });
        // La foto rechazada no queda guardada (la transacción se deshizo).
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM archivo WHERE proposito = 'FOTO_PESO'"
                + " AND establecimiento_id = ?::uuid", Long.class, finca)).isZero();

        medicionIa = medicion(400);
        String vecino = tokenNuevoCliente("Vecino");
        assertThatThrownBy(() -> estimar(vecino, id))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        ex -> assertThat(ex.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND));
    }

    // ---------------------------------------------------------------- helpers

    private static MedicionFoto medicion(double kg) {
        return new MedicionFoto(BigDecimal.valueOf(kg), new BigDecimal("150.0"), new BigDecimal("70.0"),
                new BigDecimal("185.5"), new BigDecimal("130.0"), List.of(), "falso", "AAAA");
    }

    private Map<String, Object> estimar(String tk, String animalId) throws IOException {
        LinkedMultiValueMap<String, Object> form = new LinkedMultiValueMap<>();
        form.add("foto", new ByteArrayResource(FotoQrIntegracionTest.jpeg(200, 150)) {
            @Override
            public String getFilename() {
                return "lado.jpg";
            }
        });
        return http.post().uri("/api/animales/" + animalId + "/peso-foto").header("Authorization", "Bearer " + tk)
                .contentType(MediaType.MULTIPART_FORM_DATA).body(form).retrieve().body(MAPA);
    }

    private Map<String, Object> pesada(String animalId, int kg, Map<String, Object> datos) {
        Map<String, Object> body = new HashMap<>(Map.of("tipo", "PESADA", "pesoKg", kg, "datos", datos));
        return post(token, "/api/animales/" + animalId + "/eventos", body);
    }

    private static Map<?, ?> ultimaPesada(Map<String, Object> ficha) {
        return ((List<?>) ficha.get("eventos")).stream().map(e -> (Map<?, ?>) e)
                .filter(e -> "PESADA".equals(e.get("tipo"))).findFirst().orElseThrow();
    }

    private static BigDecimal num(Map<?, ?> m, String clave) {
        return new BigDecimal(m.get(clave).toString());
    }

    private String vaca(String identificacion) {
        return (String) ((Map<?, ?>) post(token, "/api/establecimientos/" + finca + "/animales", Map.of(
                "identificacion", identificacion, "sexo", "H", "origen", "INVENTARIO_INICIAL",
                "fechaNacimiento", LocalDate.now().minusYears(4).toString())).get("animal")).get("id");
    }
}
