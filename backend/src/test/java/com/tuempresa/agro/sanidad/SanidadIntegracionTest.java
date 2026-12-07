package com.tuempresa.agro.sanidad;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.tuempresa.agro.IntegracionBase;

/** Fase 4: botiquín, aplicaciones masivas, retiro, revisiones, agenda y toros. */
class SanidadIntegracionTest extends IntegracionBase {

    private static final ZoneId CARACAS = ZoneId.of("America/Caracas");

    String token;
    String finca;
    String rodeo;

    @BeforeEach
    void preparar() {
        token = tokenNuevoCliente("Hato Sanidad");
        finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Sanidad")).get("id");
        rodeo = (String) post(token, ruta("/rodeos"), Map.of("nombre", "Cría", "proposito", "CRIA")).get("id");
    }

    @Test
    void aplicacionMasivaConRetiroCostoEIdempotencia() {
        String ivermectina = crearProducto("Ivermectina 1%", "ANTIPARASITARIO", 35, 28, 0.5);
        List<String> ids = List.of(vaca("V-1"), vaca("V-2"), vaca("V-3"));

        UUID lote = UUID.randomUUID();
        Map<String, Object> pedido = Map.of("loteId", lote.toString(), "tipo", "DESPARASITACION",
                "productoId", ivermectina, "dosis", 5, "via", "SUBCUTANEA", "rodeoId", rodeo);
        Map<String, Object> r = post(token, ruta("/sanidad/aplicaciones"), pedido);

        LocalDate hoy = LocalDate.now(CARACAS);
        assertThat(r.get("aplicados")).isEqualTo(3);
        assertThat(r.get("retiroCarneHasta")).isEqualTo(hoy.plusDays(35).toString());
        assertThat(r.get("retiroLecheHasta")).isEqualTo(hoy.plusDays(28).toString());
        assertThat(((Number) r.get("costoTotalUsd")).doubleValue()).isEqualTo(7.5);  // 3 × 5 ml × 0,5

        // Reenviar el mismo lote (p. ej. reintento sin señal) no duplica.
        Map<String, Object> otraVez = post(token, ruta("/sanidad/aplicaciones"), pedido);
        assertThat(otraVez.get("aplicados")).isEqualTo(0);
        assertThat(otraVez.get("repetidos")).isEqualTo(3);

        Map<String, Object> ficha = get(token, "/api/animales/" + ids.getFirst());
        assertThat(salud(ficha).get("retiroCarneHasta")).isEqualTo(hoy.plusDays(35).toString());
        assertThat(((Map<?, ?>) ficha.get("animal")).get("retiroCarneHasta")).isEqualTo(hoy.plusDays(35).toString());
        assertThat(eventos(ficha)).filteredOn(e -> "DESPARASITACION".equals(e.get("tipo"))).hasSize(1);
    }

    @Test
    void elRetiroBloqueaLaVentaHastaQueSeAnulaLaAplicacion() {
        String antibiotico = crearProducto("Oxitetraciclina LA", "ANTIBIOTICO", 28, 7, null);
        String id = vaca("V-10");
        post(token, ruta("/sanidad/aplicaciones"), Map.of("tipo", "TRATAMIENTO", "productoId", antibiotico,
                "dosis", 20, "animalIds", List.of(id), "diagnostico", "Neumonía"));

        Map<String, Object> venta = Map.of("tipo", "VENTA", "datos", Map.of("precioUsd", 900));
        assertThat(postFallido(token, "/api/animales/" + id + "/eventos", venta)).isEqualTo(HttpStatus.CONFLICT);

        // Otra vaca tratada hoy pero vendida ayer (venta cargada tarde, sin señal): pasa.
        String otra = vaca("V-11");
        post(token, ruta("/sanidad/aplicaciones"), Map.of("tipo", "TRATAMIENTO", "productoId", antibiotico,
                "dosis", 20, "animalIds", List.of(otra), "diagnostico", "Neumonía"));
        post(token, "/api/animales/" + otra + "/eventos", Map.of("tipo", "VENTA",
                "fecha", java.time.Instant.now().minus(1, java.time.temporal.ChronoUnit.DAYS).toString(),
                "datos", Map.of("precioUsd", 900)));

        // Si el tratamiento se cargó por error, al anularlo el retiro desaparece.
        String tratamientoId = (String) eventos(get(token, "/api/animales/" + id)).stream()
                .filter(e -> "TRATAMIENTO".equals(e.get("tipo"))).findFirst().orElseThrow().get("id");
        post(token, "/api/animales/" + id + "/eventos",
                Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", tratamientoId, "motivo", "animal equivocado")));
        assertThat(salud(get(token, "/api/animales/" + id)).get("retiroCarneHasta")).isNull();
        post(token, "/api/animales/" + id + "/eventos", venta);
    }

    @Test
    void revisionVeterinariaYAgendaDeProximasDosis() {
        String id = vaca("V-20");
        Map<String, Object> ficha = post(token, "/api/animales/" + id + "/eventos", Map.of("tipo", "REVISION",
                "datos", Map.of("condicionCorporal", 2.5, "apetito", "BAJO", "temperatura", 39.8,
                        "diagnostico", "Decaída, revisar en 3 días", "veterinario", "Dra. Pérez")));
        assertThat(((Number) salud(ficha).get("condicionCorporal")).doubleValue()).isEqualTo(2.5);
        assertThat(salud(ficha).get("apetito")).isEqualTo("BAJO");

        assertThat(postFallido(token, "/api/animales/" + id + "/eventos",
                Map.of("tipo", "REVISION", "datos", Map.of("condicionCorporal", 7)))).isEqualTo(HttpStatus.BAD_REQUEST);
        // Las aplicaciones de productos no entran por /eventos (necesitan el catálogo para el retiro).
        assertThat(postFallido(token, "/api/animales/" + id + "/eventos",
                Map.of("tipo", "VACUNACION"))).isEqualTo(HttpStatus.BAD_REQUEST);

        LocalDate proxima = LocalDate.now(CARACAS).plusDays(10);
        post(token, ruta("/sanidad/aplicaciones"), Map.of("tipo", "VACUNACION", "productoNombre", "Aftosa",
                "animalIds", List.of(id), "proximaDosis", proxima.toString()));

        Map<String, Object> agenda = get(token, ruta("/sanidad/agenda"));
        assertThat((List<?>) agenda.get("dosis")).singleElement().satisfies(d -> {
            Map<?, ?> m = (Map<?, ?>) d;
            assertThat(m.get("producto")).isEqualTo("Aftosa");
            assertThat(m.get("fecha")).isEqualTo(proxima.toString());
            assertThat(m.get("vencida")).isEqualTo(false);
        });
        assertThat((List<?>) salud(get(token, "/api/animales/" + id)).get("proximasDosis")).hasSize(1);
    }

    @Test
    void elToroQuedaComoPadreDeLaCriaYLaMadreAmamantando() {
        Map<String, Object> toro = post(token, ruta("/animales"), Map.of("identificacion", "T-1", "sexo", "M",
                "origen", "COMPRA", "fechaNacimiento", LocalDate.now().minusYears(5).toString()));
        String toroId = idDe(toro);
        String vacaId = vaca("V-30");

        post(token, "/api/animales/" + vacaId + "/eventos", Map.of("tipo", "SERVICIO",
                "fecha", Instant.now().minus(290, ChronoUnit.DAYS).toString(),
                "datos", Map.of("tipoServicio", "MONTA", "toroId", toroId)));
        Map<String, Object> madre = post(token, "/api/animales/" + vacaId + "/eventos", Map.of("tipo", "PARTO",
                "fecha", Instant.now().minus(5, ChronoUnit.DAYS).toString(),
                "cria", Map.of("identificacion", "B-1", "sexo", "H", "pesoKg", 30)));

        assertThat(((Map<?, ?>) ((Map<?, ?>) madre.get("amamantando")).get("cria")).get("identificacion"))
                .isEqualTo("B-1");
        String criaId = (String) ((Map<?, ?>) ((List<?>) madre.get("crias")).getFirst()).get("id");
        assertThat(((Map<?, ?>) get(token, "/api/animales/" + criaId).get("padre")).get("identificacion"))
                .isEqualTo("T-1");

        Map<?, ?> comoPadre = (Map<?, ?>) get(token, "/api/animales/" + toroId).get("comoPadre");
        assertThat(comoPadre.get("servicios")).isEqualTo(1);
        assertThat(comoPadre.get("crias")).isEqualTo(1);

        // Un "toro" que es hembra no se acepta.
        assertThat(postFallido(token, "/api/animales/" + vacaId + "/eventos", Map.of("tipo", "SERVICIO",
                "datos", Map.of("toroId", vaca("V-31"))))).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void enAplicacionPorRodeoConFechaPasadaSeOmitenLosNacidosDespues() {
        vaca("V-50");
        // Becerro nacido hace 10 días, en el mismo rodeo.
        post(token, ruta("/animales"), Map.of("identificacion", "B-50", "sexo", "M", "origen", "NACIMIENTO",
                "rodeoId", rodeo, "fechaNacimiento", LocalDate.now(CARACAS).minusDays(10).toString()));

        Map<String, Object> r = post(token, ruta("/sanidad/aplicaciones"), Map.of("tipo", "DESPARASITACION",
                "productoNombre", "Ivermectina", "rodeoId", rodeo,
                "fecha", Instant.now().minus(30, ChronoUnit.DAYS).toString()));
        assertThat(r.get("aplicados")).isEqualTo(1);
        assertThat(r.get("omitidos")).isEqualTo(1);
    }

    @Test
    void otroClienteNoPuedeAplicarEnFincaAjena() {
        String id = vaca("V-40");
        String ajeno = tokenNuevoCliente("Vecino");
        assertThat(postFallido(ajeno, ruta("/sanidad/aplicaciones"), Map.of("tipo", "VACUNACION",
                "productoNombre", "x", "animalIds", List.of(id)))).isEqualTo(HttpStatus.NOT_FOUND);
    }

    // ---------------------------------------------------------------- helpers

    private String ruta(String s) {
        return "/api/establecimientos/" + finca + s;
    }

    private String vaca(String identificacion) {
        return idDe(post(token, ruta("/animales"), Map.of("identificacion", identificacion, "sexo", "H",
                "origen", "INVENTARIO_INICIAL", "rodeoId", rodeo, "partosPrevios", 1,
                "fechaNacimiento", LocalDate.now().minusYears(4).toString())));
    }

    private String crearProducto(String nombre, String tipo, int retiroCarne, int retiroLeche, Double costo) {
        Map<String, Object> body = new HashMap<>(Map.of("nombre", nombre, "tipo", tipo,
                "retiroCarneDias", retiroCarne, "retiroLecheDias", retiroLeche));
        if (costo != null) {
            body.put("costoUnidadUsd", costo);
        }
        return (String) post(token, "/api/sanidad/productos", body).get("id");
    }

    private static String idDe(Map<String, Object> detalle) {
        return (String) ((Map<?, ?>) detalle.get("animal")).get("id");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> salud(Map<String, Object> ficha) {
        return (Map<String, Object>) ficha.get("salud");
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> eventos(Map<String, Object> ficha) {
        return (List<Map<String, Object>>) ficha.get("eventos");
    }
}
