package com.tuempresa.agro.recursos;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

class PastoreoIntegracionTest extends IntegracionBase {

    private static String hace(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    /** Cuadrado de lado {@code grados} con esquina en (lat, lng): [lat, lng] por vértice. */
    private static List<List<Double>> cuadrado(double lat, double lng, double grados) {
        return List.of(List.of(lat, lng), List.of(lat, lng + grados), List.of(lat + grados, lng + grados),
                List.of(lat + grados, lng));
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> potrero(Map<String, Object> panel, String nombre) {
        return ((List<Map<String, Object>>) panel.get("potreros")).stream()
                .filter(p -> p.get("nombre").equals(nombre)).findFirst().orElseThrow();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> rodeo(Map<String, Object> panel, String id) {
        return ((List<Map<String, Object>>) panel.get("rodeos")).stream()
                .filter(p -> p.get("id").equals(id)).findFirst().orElseThrow();
    }

    private static double num(Object v) {
        return ((Number) v).doubleValue();
    }

    private Map<String, Object> mover(String t, String finca, String rodeo, String potrero, String fecha) {
        Map<String, Object> m = new HashMap<>(Map.of("id", UUID.randomUUID().toString(), "rodeoId", rodeo, "fecha", fecha));
        if (potrero != null) {
            m.put("potreroId", potrero);
        }
        return post(t, "/api/establecimientos/" + finca + "/pastoreo/movimientos", m);
    }

    private HttpStatus moverFallido(String t, String finca, String rodeo, String potrero, String fecha) {
        try {
            mover(t, finca, rodeo, potrero, fecha);
        } catch (HttpClientErrorException e) {
            return HttpStatus.valueOf(e.getStatusCode().value());
        }
        throw new AssertionError("Se esperaba un error");
    }

    @Test
    void potrerosConPoligonoRotacionDeRodeosYAgua() {
        String t = tokenNuevoCliente("Hato Llanero");
        String finca = (String) post(t, "/api/establecimientos",
                Map.of("nombre", "Hato La Esperanza", "latitud", 8.0, "longitud", -67.5)).get("id");
        String base = "/api/establecimientos/" + finca;

        // Polígono de 0,009° × 0,009° a 8° N ≈ 1 km × 0,99 km ≈ 98 ha (calculado sobre el elipsoide).
        String p1 = UUID.randomUUID().toString();
        Map<String, Object> alta = Map.of("id", p1, "nombre", "Potrero 1", "vertices", cuadrado(8.0, -67.5, 0.009),
                "pasto", "Brachiaria", "descansoObjetivoDias", 28);
        var panel = post(t, base + "/potreros", alta);
        post(t, base + "/potreros", alta); // reintento: no duplica
        var pot1 = potrero(panel, "Potrero 1");
        assertThat(num(pot1.get("superficieHa"))).isBetween(96.0, 100.0);
        assertThat(pot1.get("estado")).isEqualTo("SIN_USO");
        assertThat((List<?>) pot1.get("vertices")).hasSize(4);
        assertThat(num(pot1.get("centroLat"))).isBetween(8.0, 8.009);
        assertThat(num(panel.get("centroLat"))).isEqualTo(8.0); // la ubicación de la finca

        // Sin polígono, con superficie a mano. "Potrero 10" va después de "Potrero 2".
        post(t, base + "/potreros", Map.of("nombre", "Potrero 10", "superficieHa", 12.5));
        panel = post(t, base + "/potreros", Map.of("nombre", "Potrero 2", "vertices", cuadrado(8.0, -67.49, 0.004)));
        @SuppressWarnings("unchecked")
        var nombres = ((List<Map<String, Object>>) panel.get("potreros")).stream().map(p -> p.get("nombre")).toList();
        assertThat(nombres).containsExactly("Potrero 1", "Potrero 2", "Potrero 10");
        String p2 = (String) potrero(panel, "Potrero 2").get("id");

        // Nombre repetido (sin distinguir mayúsculas) y bordes cruzados (moño).
        assertThat(postFallido(t, base + "/potreros", Map.of("nombre", "potrero 1"))).isEqualTo(HttpStatus.CONFLICT);
        assertThat(postFallido(t, base + "/potreros", Map.of("nombre", "Moño", "vertices", List.of(
                List.of(8.0, -67.5), List.of(8.01, -67.49), List.of(8.0, -67.49), List.of(8.01, -67.5)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // Rodeo con dos vacas (450 + 400 kg = 1,9 UA).
        String rodeo = (String) post(t, base + "/rodeos", Map.of("nombre", "Vacas paridas", "proposito", "CRIA")).get("id");
        for (var v : List.of(Map.of("id", "V-1", "kg", 450), Map.of("id", "V-2", "kg", 400))) {
            post(t, base + "/animales", Map.of("identificacion", v.get("id"), "sexo", "H", "origen", "COMPRA",
                    "fechaNacimiento", LocalDate.now().minusYears(4).toString(), "fechaIngreso", hace(100),
                    "pesoKg", v.get("kg"), "rodeoId", rodeo));
        }

        // Entra al potrero 1 hace 40 días, pasa al 2 hace 10.
        panel = mover(t, finca, rodeo, p1, hace(40));
        assertThat(potrero(panel, "Potrero 1").get("estado")).isEqualTo("OCUPADO");
        assertThat(potrero(panel, "Potrero 1").get("diasOcupacion")).isEqualTo(40);
        assertThat(num(potrero(panel, "Potrero 1").get("cargaUaHa"))).isBetween(0.019, 0.020); // 1,9 UA / ~98 ha
        assertThat(moverFallido(t, finca, rodeo, p1, hace(39))).isEqualTo(HttpStatus.CONFLICT); // ya está ahí

        panel = mover(t, finca, rodeo, p2, hace(10));
        var pot1Ahora = potrero(panel, "Potrero 1");
        assertThat(pot1Ahora.get("estado")).isEqualTo("DESCANSO");
        assertThat(pot1Ahora.get("diasDescanso")).isEqualTo(10);
        assertThat(pot1Ahora.get("listoEl")).isEqualTo(LocalDate.now(RecursosService.ZONA).minusDays(10).plusDays(28).toString());
        assertThat(potrero(panel, "Potrero 2").get("estado")).isEqualTo("OCUPADO");
        var ubic = rodeo(panel, rodeo);
        assertThat(ubic.get("potreroId")).isEqualTo(p2);
        assertThat(ubic.get("cabezas")).isEqualTo(2);
        assertThat(num(ubic.get("ua"))).isEqualTo(1.9);
        assertThat(panel.get("ocupados")).isEqualTo(1);
        assertThat(panel.get("enDescanso")).isEqualTo(1);

        // Un movimiento anterior al último (llegó tarde sin señal) no se puede encajar.
        assertThat(moverFallido(t, finca, rodeo, p1, hace(20))).isEqualTo(HttpStatus.CONFLICT);

        // Anular la estadía actual devuelve el rodeo al potrero 1.
        String registro = (String) ubic.get("registroId");
        panel = post(t, "/api/pastoreo/" + registro + "/anular", Map.of("motivo", "Era otro rodeo"));
        assertThat(rodeo(panel, rodeo).get("potreroId")).isEqualTo(p1);
        assertThat(potrero(panel, "Potrero 1").get("estado")).isEqualTo("OCUPADO");
        assertThat(potrero(panel, "Potrero 2").get("estado")).isEqualTo("SIN_USO");

        // Sale hace 30 días sin destino: el potrero 1 cumple el descanso (28 días) y queda listo.
        panel = mover(t, finca, rodeo, null, hace(30));
        assertThat(potrero(panel, "Potrero 1").get("estado")).isEqualTo("LISTO");
        assertThat(rodeo(panel, rodeo).get("potreroId")).isNull();

        // No se da de baja un potrero ocupado; uno vacío sí.
        mover(t, finca, rodeo, p2, hace(1));
        var edicion = Map.<String, Object>of("nombre", "Potrero 2", "activo", false);
        try {
            http.put().uri("/api/potreros/" + p2).header("Authorization", "Bearer " + t).body(edicion).retrieve().toBodilessEntity();
            throw new AssertionError("Se esperaba 409");
        } catch (HttpClientErrorException e) {
            assertThat(e.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        }

        // Historial del potrero 1: la estadía de 30 días y la anulada del 2 no cuenta aquí.
        var detalle = get(t, "/api/potreros/" + p1);
        assertThat((List<?>) detalle.get("historial")).hasSize(1);
        assertThat(detalle.get("promedioOcupacionDias")).isEqualTo(10); // de hace 40 a hace 30
        var det2 = get(t, "/api/potreros/" + p2);
        @SuppressWarnings("unchecked")
        var hist2 = (List<Map<String, Object>>) det2.get("historial");
        assertThat(hist2).hasSize(2);
        assertThat(hist2.get(1).get("anulado")).isEqualTo(true);

        // Agua: un jagüey en el potrero 1 que se seca.
        String jaguey = UUID.randomUUID().toString();
        panel = post(t, base + "/fuentes-agua", Map.of("id", jaguey, "nombre", "Jagüey del medio", "tipo", "JAGUEY",
                "potreroId", p1, "latitud", 8.004, "longitud", -67.496));
        assertThat((List<?>) panel.get("fuentes")).hasSize(1);
        assertThat(postFallido(t, base + "/fuentes-agua", Map.of("nombre", "jagüey del medio", "tipo", "POZO")))
                .isEqualTo(HttpStatus.CONFLICT);
        http.put().uri("/api/fuentes-agua/" + jaguey + "/estado").header("Authorization", "Bearer " + t)
                .body(Map.of("estado", "SECA", "observacion", "Verano")).retrieve().toBodilessEntity();
        @SuppressWarnings("unchecked")
        var fuentes = (List<Map<String, Object>>) get(t, "/api/potreros/" + p1).get("fuentes");
        assertThat(fuentes.getFirst().get("estado")).isEqualTo("SECA");

        // Otro cliente no ve nada.
        String vecino = tokenNuevoCliente("Vecino");
        try {
            get(vecino, "/api/potreros/" + p1);
            throw new AssertionError("Se esperaba 404");
        } catch (HttpClientErrorException e) {
            assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        }
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM potrero", Long.class)).isZero(); // RLS sin tenant
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> loteEnPanel(Map<String, Object> panel, String id) {
        return ((List<Map<String, Object>>) panel.get("lotes")).stream()
                .filter(p -> p.get("id").equals(id)).findFirst().orElseThrow();
    }

    @Test
    void lotesDeCerdosEnPotreros() {
        String t = tokenNuevoCliente("Granja Porcina");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Porqueriza")).get("id");
        String otra = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Anexo")).get("id");
        String base = "/api/establecimientos/" + finca;
        String piquete = (String) potrero(post(t, base + "/potreros",
                Map.of("nombre", "Piquete", "superficieHa", 2)), "Piquete").get("id");
        String otroAnexo = (String) potrero(post(t, "/api/establecimientos/" + otra + "/potreros",
                Map.of("nombre", "Anexo 1", "superficieHa", 3)), "Anexo 1").get("id");

        // 20 cerdos de 45 kg = 900 kg = 2 UA; 10 cerdos sin pesar cuentan 60 kg cada uno.
        @SuppressWarnings("unchecked")
        String lote = (String) ((Map<String, Object>) post(t, base + "/lotes", Map.of("codigo", "C-1", "especieId", 2,
                "proposito", "ENGORDE", "cantidad", 20, "pesoPromedioKg", 45, "fechaIngreso", hace(30)))
                .get("lote")).get("id");
        @SuppressWarnings("unchecked")
        String lote2 = (String) ((Map<String, Object>) post(t, base + "/lotes", Map.of("codigo", "C-2", "especieId", 2,
                "proposito", "ENGORDE", "cantidad", 10, "fechaIngreso", hace(30))).get("lote")).get("id");

        var panel = get(t, base + "/pastoreo");
        assertThat(loteEnPanel(panel, lote2).get("ua")).isEqualTo(1.3); // 600 kg
        assertThat(loteEnPanel(panel, lote).get("potreroId")).isNull();

        // Rodeo y lote a la vez, o ninguno: 400.
        String rodeo = (String) post(t, base + "/rodeos", Map.of("nombre", "Madres", "proposito", "CRIA")).get("id");
        assertThat(postFallido(t, base + "/pastoreo/movimientos", Map.of("id", UUID.randomUUID().toString(),
                "rodeoId", rodeo, "loteId", lote, "potreroId", piquete))).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, base + "/pastoreo/movimientos", Map.of("id", UUID.randomUUID().toString(),
                "potreroId", piquete))).isEqualTo(HttpStatus.BAD_REQUEST);
        // Un lote de otra finca no entra a este piquete.
        assertThat(postFallido(t, "/api/establecimientos/" + otra + "/pastoreo/movimientos", Map.of(
                "id", UUID.randomUUID().toString(), "loteId", lote, "potreroId", otroAnexo)))
                .isEqualTo(HttpStatus.NOT_FOUND);

        panel = post(t, base + "/pastoreo/movimientos", Map.of("id", UUID.randomUUID().toString(), "loteId", lote,
                "potreroId", piquete, "fecha", hace(10)));
        var pq = potrero(panel, "Piquete");
        assertThat(pq.get("estado")).isEqualTo("OCUPADO");
        @SuppressWarnings("unchecked")
        var ocupante = ((List<Map<String, Object>>) pq.get("ocupantes")).getFirst();
        assertThat(ocupante).containsEntry("rodeo", "Lote C-1").containsEntry("loteId", lote).containsEntry("cabezas", 20);
        assertThat(num(pq.get("cargaUaHa"))).isEqualTo(1.0); // 2 UA en 2 ha
        assertThat(loteEnPanel(panel, lote).get("potreroId")).isEqualTo(piquete);
        @SuppressWarnings("unchecked")
        var hist = (List<Map<String, Object>>) get(t, "/api/potreros/" + piquete).get("historial");
        assertThat(hist.getFirst()).containsEntry("rodeo", "Lote C-1").containsEntry("loteId", lote);

        // Se traslada a la otra finca: el piquete queda libre y allá se mete en un potrero.
        post(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "TRASLADO",
                "fecha", hace(5), "datos", Map.of("destinoId", otra)));
        assertThat(potrero(get(t, base + "/pastoreo"), "Piquete").get("estado")).isEqualTo("SIN_USO");
        panel = post(t, "/api/establecimientos/" + otra + "/pastoreo/movimientos", Map.of(
                "id", UUID.randomUUID().toString(), "loteId", lote, "potreroId", otroAnexo, "fecha", hace(4)));
        assertThat(potrero(panel, "Anexo 1").get("estado")).isEqualTo("OCUPADO");
        assertThat(potrero(get(t, base + "/pastoreo"), "Piquete").get("estado")).isEqualTo("DESCANSO");

        // Un lote cerrado (murieron todos) no se mueve.
        post(t, "/api/lotes/" + lote2 + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "MORTALIDAD",
                "cantidad", 10));
        assertThat(postFallido(t, base + "/pastoreo/movimientos", Map.of("id", UUID.randomUUID().toString(),
                "loteId", lote2, "potreroId", piquete))).isEqualTo(HttpStatus.CONFLICT);
    }

    private void estadoFuente(String t, String fuente, Map<String, Object> cuerpo) {
        http.put().uri("/api/fuentes-agua/" + fuente + "/estado").header("Authorization", "Bearer " + t)
                .body(cuerpo).retrieve().toBodilessEntity();
    }

    private HttpStatus estadoFuenteFallido(String t, String fuente, Map<String, Object> cuerpo) {
        try {
            estadoFuente(t, fuente, cuerpo);
        } catch (HttpClientErrorException e) {
            return HttpStatus.valueOf(e.getStatusCode().value());
        }
        throw new AssertionError("Se esperaba un error");
    }

    @Test
    void potrerosSuperpuestosYHistorialDelAgua() {
        String t = tokenNuevoCliente("Hato Superpuesto");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Cerca")).get("id");
        String base = "/api/establecimientos/" + finca;

        // A y B comparten la cerca (solo se tocan); C pisa la mitad de B.
        post(t, base + "/potreros", Map.of("nombre", "A", "vertices", cuadrado(8.0, -67.5, 0.004)));
        post(t, base + "/potreros", Map.of("nombre", "B", "vertices", cuadrado(8.0, -67.496, 0.004)));
        var panel = post(t, base + "/potreros", Map.of("nombre", "C", "vertices", cuadrado(8.0, -67.494, 0.004)));
        assertThat((List<?>) potrero(panel, "A").get("superpuestoCon")).isEmpty();
        assertThat(potrero(panel, "B").get("superpuestoCon")).isEqualTo(List.of("C"));
        assertThat(potrero(panel, "C").get("superpuestoCon")).isEqualTo(List.of("B"));
        String c = (String) potrero(panel, "C").get("id");
        @SuppressWarnings("unchecked")
        var detalle = (Map<String, Object>) get(t, "/api/potreros/" + c).get("potrero");
        assertThat(detalle.get("superpuestoCon")).isEqualTo(List.of("B"));

        // Al dar de baja C, el aviso desaparece.
        http.put().uri("/api/potreros/" + c).header("Authorization", "Bearer " + t)
                .body(Map.of("nombre", "C", "activo", false)).retrieve().toBodilessEntity();
        assertThat((List<?>) potrero(get(t, base + "/pastoreo"), "B").get("superpuestoCon")).isEmpty();

        // Historial del agua: alta (operativa), se seca, vuelve. Solo cuentan los cambios de estado.
        String pozo = UUID.randomUUID().toString();
        post(t, base + "/fuentes-agua", Map.of("id", pozo, "nombre", "Pozo 1", "tipo", "POZO"));
        estadoFuente(t, pozo, Map.of("estado", "SECA", "observacion", "Verano"));
        estadoFuente(t, pozo, Map.of("estado", "SECA", "observacion", "Sigue seco")); // misma: solo la nota
        estadoFuente(t, pozo, Map.of("estado", "OPERATIVA"));
        // Antes del último cambio o en el futuro, no.
        assertThat(estadoFuenteFallido(t, pozo, Map.of("estado", "BAJA", "fecha", hace(3))))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(estadoFuenteFallido(t, pozo, Map.of("estado", "BAJA",
                "fecha", Instant.now().plus(2, ChronoUnit.DAYS).toString()))).isEqualTo(HttpStatus.BAD_REQUEST);

        var hist = get(t, "/api/fuentes-agua/" + pozo + "/historial");
        @SuppressWarnings("unchecked")
        var tramos = (List<Map<String, Object>>) hist.get("tramos");
        assertThat(tramos).extracting(x -> x.get("estado")).containsExactly("OPERATIVA", "SECA", "OPERATIVA");
        assertThat(tramos.getFirst().get("hasta")).isNull();
        assertThat(tramos.get(1).get("observacion")).isEqualTo("Verano");
        @SuppressWarnings("unchecked")
        var fuente = (Map<String, Object>) hist.get("fuente");
        assertThat(fuente.get("estado")).isEqualTo("OPERATIVA");
        assertThat(fuente.get("observacion")).isEqualTo("Sigue seco");

        // Otro cliente no la ve.
        try {
            get(tokenNuevoCliente("Vecino del pozo"), "/api/fuentes-agua/" + pozo + "/historial");
            throw new AssertionError("Se esperaba 404");
        } catch (HttpClientErrorException e) {
            assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        }
    }
}
