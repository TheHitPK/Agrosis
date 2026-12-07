package com.tuempresa.agro.sanidad;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.util.LinkedMultiValueMap;

import com.tuempresa.agro.IntegracionBase;
import com.tuempresa.agro.reportes.Periodo;

/** Guías de movilización (SIGMAV) y su enlace con la venta de animales y lotes. */
@SuppressWarnings("unchecked")
class GuiasIntegracionTest extends IntegracionBase {

    String t;
    String finca;
    String v1;
    String v2;
    String v3;
    String lote;
    LocalDate hoy;

    @BeforeEach
    void preparar() {
        t = tokenNuevoCliente("Hato Guías");
        finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Guía")).get("id");
        hoy = LocalDate.now(Periodo.ZONA);
        Instant hace30 = Instant.now().minus(30, ChronoUnit.DAYS);
        v1 = animal("V-1", hace30);
        v2 = animal("V-2", hace30);
        v3 = animal("V-3", hace30);
        lote = UUID.randomUUID().toString();
        post(t, ruta("/lotes"), Map.of("id", lote, "codigo", "G1-L1", "especieId", 6, "proposito", "ENGORDE",
                "fechaIngreso", hace30.toString(), "cantidad", 500));
    }

    @Test
    void laVentaSeEnlazaConLaGuiaQueLaAmpara() {
        String id = UUID.randomUUID().toString();
        Map<String, Object> pedido = guia(id, "sig-001", "VENTA", hoy.minusDays(1), hoy.plusDays(2),
                List.of(v1, v2), List.of(Map.of("loteId", lote, "cantidad", 300)));
        pedido.put("destinoRif", "j123456789");
        pedido.put("placa", "a12bc3d");
        pedido.put("certificados", List.of(Map.of("tipo", "BRUCELOSIS", "numero", "B-77",
                "fecha", hoy.minusDays(20).toString())));
        var g = post(t, ruta("/guias"), pedido);
        assertThat(g).containsEntry("numero", "SIG-001").containsEntry("estado", "VIGENTE")
                .containsEntry("destinoRif", "J-12345678-9").containsEntry("placa", "A12BC3D");
        assertThat(num(g, "cabezas")).isEqualTo(302.0);
        assertThat((List<?>) g.get("animales")).hasSize(2);
        assertThat((List<Map<String, Object>>) g.get("certificados")).singleElement()
                .satisfies(c -> assertThat(c).containsEntry("tipo", "BRUCELOSIS").containsEntry("numero", "B-77"));

        // Reenviar la misma guía (sin señal) no la duplica; otro id con el mismo número sí choca.
        post(t, ruta("/guias"), pedido);
        assertThat(getLista(t, ruta("/guias"))).hasSize(1);
        assertThat(postFallido(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "SIG-001", "VENTA",
                hoy, hoy, List.of(v3), null))).isEqualTo(HttpStatus.CONFLICT);

        // Para elegir la guía al vender: solo las que amparan a ese animal.
        assertThat(getLista(t, ruta("/guias?animalId=" + v2))).singleElement()
                .satisfies(x -> assertThat(x).containsEntry("id", id));
        assertThat(getLista(t, ruta("/guias?animalId=" + v3))).isEmpty();
        assertThat(getLista(t, ruta("/guias?loteId=" + lote))).hasSize(1);

        // Venta de V-1 con la guía: el historial guarda el número.
        var ficha = post(t, "/api/animales/" + v1 + "/eventos", venta(id, null));
        Map<String, Object> ev = ((List<Map<String, Object>>) ficha.get("eventos")).getFirst();
        assertThat((Map<String, Object>) ev.get("datos")).containsEntry("guiaMovilizacion", "SIG-001")
                .containsEntry("guiaId", id);
        // V-3 no está en la guía.
        assertThat(postFallido(t, "/api/animales/" + v3 + "/eventos", venta(id, null)))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        // Las ventas de finanzas muestran la guía.
        assertThat(getLista(t, "/api/finanzas/ventas?establecimientoId=" + finca)).singleElement()
                .satisfies(v -> assertThat(v).containsEntry("guiaMovilizacion", "SIG-001"));

        // Lote: la guía ampara 300; se venden 200, después 150 no caben, 100 sí.
        String ev2 = "/api/lotes/" + lote + "/eventos";
        post(t, ev2, ventaLote(id, 200));
        assertThat(postFallido(t, ev2, ventaLote(id, 150))).isEqualTo(HttpStatus.CONFLICT);
        post(t, ev2, ventaLote(id, 100));

        var d = get(t, "/api/guias/" + id);
        assertThat(num(d, "vendidos")).isEqualTo(301.0);
        assertThat((List<Map<String, Object>>) d.get("animales"))
                .extracting(a -> ((Map<String, Object>) a.get("animal")).get("identificacion") + ":" + a.get("vendido"))
                .containsExactly("V-1:true", "V-2:false");
        assertThat((List<Map<String, Object>>) d.get("lotes")).singleElement()
                .satisfies(l -> assertThat(l).containsEntry("codigo", "G1-L1").containsEntry("vendidos", 300));

        // Con ventas registradas no se anula.
        assertThat(postFallido(t, "/api/guias/" + id + "/anular", Map.of("motivo", "x")))
                .isEqualTo(HttpStatus.CONFLICT);

        // Vendido todo lo amparado: la guía queda USADA.
        post(t, "/api/animales/" + v2 + "/eventos", venta(id, null));
        assertThat(get(t, "/api/guias/" + id)).containsEntry("estado", "USADA");
    }

    @Test
    void vencimientoAnulacionYValidaciones() {
        // Vencida: la venta de hoy no entra, la de un día dentro de la vigencia sí.
        String vieja = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(vieja, "SIG-OLD", "BENEFICIO", hoy.minusDays(10), hoy.minusDays(5),
                List.of(v1, v2), null));
        assertThat(getLista(t, ruta("/guias"))).singleElement()
                .satisfies(g -> assertThat(g).containsEntry("estado", "VENCIDA"));
        assertThat(postFallido(t, "/api/animales/" + v1 + "/eventos", venta(vieja, null)))
                .isEqualTo(HttpStatus.CONFLICT);
        post(t, "/api/animales/" + v1 + "/eventos",
                venta(vieja, hoy.minusDays(7).atTime(10, 0).atZone(Periodo.ZONA).toInstant()));
        // Antes de emitida tampoco.
        assertThat(postFallido(t, "/api/animales/" + v2 + "/eventos",
                venta(vieja, hoy.minusDays(12).atTime(10, 0).atZone(Periodo.ZONA).toInstant())))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // Un traslado no ampara una venta.
        String traslado = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(traslado, "SIG-T", "TRASLADO", hoy, hoy.plusDays(1), List.of(v3), null));
        assertThat(postFallido(t, "/api/animales/" + v3 + "/eventos", venta(traslado, null)))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // Anulada: no ampara ventas y su número se puede volver a cargar.
        var anulada = post(t, "/api/guias/" + traslado + "/anular", Map.of("motivo", "Mal cargada"));
        assertThat(anulada).containsEntry("estado", "ANULADA").containsEntry("motivoAnulacion", "Mal cargada");
        assertThat(postFallido(t, "/api/animales/" + v3 + "/eventos", venta(traslado, null)))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(getLista(t, ruta("/guias"))).hasSize(1);
        assertThat(getLista(t, ruta("/guias?incluirAnuladas=true"))).hasSize(2);
        post(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "sig-t", "VENTA", hoy, hoy, List.of(v3), null));

        // Validaciones del alta.
        assertThat(postFallido(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "X1", "VENTA", hoy,
                hoy.minusDays(1), List.of(v3), null))).isEqualTo(HttpStatus.BAD_REQUEST);       // vence antes
        assertThat(postFallido(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "X2", "VENTA", hoy, hoy,
                List.of(), null))).isEqualTo(HttpStatus.BAD_REQUEST);                          // vacía
        assertThat(postFallido(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "X3", "VENTA", hoy, hoy,
                List.of(v1), null))).isEqualTo(HttpStatus.BAD_REQUEST);                        // V-1 ya vendido
        assertThat(postFallido(t, ruta("/guias"), guia(UUID.randomUUID().toString(), "X4", "VENTA", hoy, hoy,
                null, List.of(Map.of("loteId", lote, "cantidad", 501))))).isEqualTo(HttpStatus.BAD_REQUEST);
        String otraFinca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Otra")).get("id");
        assertThat(postFallido(t, "/api/establecimientos/" + otraFinca + "/guias", guia(UUID.randomUUID().toString(),
                "X5", "VENTA", hoy, hoy, List.of(v3), null))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Otra cuenta no ve la guía.
        String ajeno = tokenNuevoCliente("Vecino");
        assertThat(estado(() -> get(ajeno, "/api/guias/" + vieja))).isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void documentoDeLaGuia() {
        String id = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(id, "SIG-DOC", "VENTA", hoy, hoy.plusDays(3), List.of(v1), null));
        byte[] pdf = "%PDF-1.4\n1 0 obj <<>> endobj\ntrailer <<>>\n%%EOF".getBytes(StandardCharsets.US_ASCII);

        LinkedMultiValueMap<String, Object> form = new LinkedMultiValueMap<>();
        form.add("archivo", new ByteArrayResource(pdf) {
            @Override
            public String getFilename() {
                return "guia.pdf";
            }
        });
        var g = http.post().uri("/api/guias/" + id + "/documento").header("Authorization", "Bearer " + t)
                .contentType(MediaType.MULTIPART_FORM_DATA).body(form).retrieve().body(MAPA);
        assertThat(g.get("documentoTipo")).isEqualTo("application/pdf");
        var bajada = http.get().uri("/api/archivos/" + g.get("documentoId")).header("Authorization", "Bearer " + t)
                .retrieve().toEntity(byte[].class);
        assertThat(bajada.getBody()).isEqualTo(pdf);
        assertThat(getLista(t, ruta("/guias"))).singleElement()
                .satisfies(x -> assertThat(x.get("documentoId")).isEqualTo(g.get("documentoId")));
    }

    // ---------------------------------------------------------------- helpers

    @Test
    void ventaDeVariosAnimalesConUnaGuia() {
        String guiaId = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(guiaId, "SIG-9", "BENEFICIO", hoy, hoy.plusDays(2), List.of(v1, v2), null));

        // V-3 no está en la guía: no se vende ninguno y el mensaje dice cuál falló.
        String ventaId = UUID.randomUUID().toString();
        Map<String, Object> pedido = new HashMap<>(Map.of("id", ventaId, "guiaId", guiaId, "comprador", "Frigorífico",
                "precioTotalUsd", 1000, "animales", List.of(
                        Map.of("animalId", v1, "pesoKg", 500), Map.of("animalId", v2, "pesoKg", 300),
                        Map.of("animalId", v3, "pesoKg", 400))));
        var error = org.junit.jupiter.api.Assertions.assertThrows(
                org.springframework.web.client.HttpClientErrorException.class,
                () -> post(t, ruta("/ventas-animales"), pedido));
        assertThat(error.getStatusCode().value()).isEqualTo(400);
        assertThat(error.getResponseBodyAsString(StandardCharsets.UTF_8)).contains("V-3");
        assertThat(((Map<String, Object>) get(t, "/api/animales/" + v1).get("animal")).get("estado")).isEqualTo("ACTIVO");

        // Los dos de la guía: 1000 USD repartidos por peso (500 y 300 kg).
        pedido.put("animales", List.of(Map.of("animalId", v1, "pesoKg", 500), Map.of("animalId", v2, "pesoKg", 300)));
        var r = post(t, ruta("/ventas-animales"), pedido);
        assertThat(r).containsEntry("registradas", 2).containsEntry("guiaMovilizacion", "SIG-9");
        assertThat(num(r, "totalUsd")).isEqualTo(1000.0);
        assertThat(num(r, "kgTotal")).isEqualTo(800.0);
        assertThat((List<Map<String, Object>>) r.get("animales"))
                .extracting(l -> ((Number) l.get("precioUsd")).doubleValue()).containsExactly(625.0, 375.0);
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("estado", "USADA");
        assertThat(getLista(t, "/api/finanzas/ventas?establecimientoId=" + finca)).hasSize(2)
                .allSatisfy(v -> assertThat(v).containsEntry("guiaMovilizacion", "SIG-9")
                        .containsEntry("comprador", "Frigorífico"));

        // Reenviar la misma venta (sin señal) no duplica.
        assertThat(post(t, ruta("/ventas-animales"), pedido)).containsEntry("registradas", 0)
                .containsEntry("yaRegistradas", 2);

        // Validaciones del precio.
        Map<String, Object> porKilo = new HashMap<>(Map.of("id", UUID.randomUUID().toString(), "precioKgUsd", 2,
                "animales", List.of(Map.of("animalId", v3))));
        assertThat(postFallido(t, ruta("/ventas-animales"), porKilo)).isEqualTo(HttpStatus.BAD_REQUEST); // sin peso
        porKilo.put("precioTotalUsd", 10);
        porKilo.put("animales", List.of(Map.of("animalId", v3, "pesoKg", 400)));
        assertThat(postFallido(t, ruta("/ventas-animales"), porKilo)).isEqualTo(HttpStatus.BAD_REQUEST); // los dos
        porKilo.remove("precioTotalUsd");
        var sola = post(t, ruta("/ventas-animales"), porKilo);
        assertThat(num(sola, "totalUsd")).isEqualTo(800.0);
        // Un animal ya vendido no se vuelve a vender en otra venta.
        assertThat(postFallido(t, ruta("/ventas-animales"), Map.of("id", UUID.randomUUID().toString(),
                "animales", List.of(Map.of("animalId", v3))))).isEqualTo(HttpStatus.CONFLICT);
    }

    @Test
    void trasladoEntreFincasPropias() {
        String destino = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Destino")).get("id");
        String rodeo = (String) post(t, "/api/establecimientos/" + destino + "/rodeos",
                Map.of("nombre", "Ceba", "proposito", "CEBA")).get("id");
        // En el destino ya hay un V-2.
        post(t, "/api/establecimientos/" + destino + "/animales", Map.of("identificacion", "V-2", "sexo", "M",
                "origen", "COMPRA", "fechaNacimiento", hoy.minusYears(2).toString(), "pesoKg", 400));
        // Alimento de la finca de origen hace 20 días: se reparte entre V-1, V-2 y V-3.
        post(t, "/api/finanzas/gastos", Map.of("fecha", hoy.minusDays(20).toString(), "establecimientoId", finca,
                "moneda", "USD", "items", List.of(
                        Map.of("descripcion", "Alimento", "categoria", "ALIMENTO", "cantidad", 1, "precioUnitario", 90))));

        String guiaVenta = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(guiaVenta, "SIG-V", "VENTA", hoy.minusDays(12), hoy, List.of(v1), null));
        String guiaId = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(guiaId, "SIG-T", "TRASLADO", hoy.minusDays(12), hoy, List.of(v1, v2), null));
        Instant hace10 = Instant.now().minus(10, ChronoUnit.DAYS);

        // V-2 choca con el arete del destino: no se mueve ninguno.
        String trasladoId = UUID.randomUUID().toString();
        Map<String, Object> pedido = new HashMap<>(Map.of("id", trasladoId, "fecha", hace10.toString(),
                "destinoId", destino, "rodeoId", rodeo, "guiaId", guiaId, "animalIds", List.of(v1, v2)));
        var error = org.junit.jupiter.api.Assertions.assertThrows(
                org.springframework.web.client.HttpClientErrorException.class,
                () -> post(t, ruta("/traslados"), pedido));
        assertThat(error.getStatusCode().value()).isEqualTo(409);
        assertThat(error.getResponseBodyAsString(StandardCharsets.UTF_8)).contains("V-2");
        assertThat(((Map<String, Object>) get(t, "/api/animales/" + v1).get("animal")).get("establecimientoId"))
                .isEqualTo(finca);

        // Una guía de venta no ampara un traslado; un rodeo de otra finca tampoco vale.
        pedido.put("animalIds", List.of(v1));
        pedido.put("guiaId", guiaVenta);
        assertThat(postFallido(t, ruta("/traslados"), pedido)).isEqualTo(HttpStatus.BAD_REQUEST);
        pedido.put("guiaId", guiaId);
        pedido.put("destinoId", finca);
        assertThat(postFallido(t, ruta("/traslados"), pedido)).isEqualTo(HttpStatus.BAD_REQUEST); // misma finca
        pedido.put("destinoId", destino);

        var r = post(t, ruta("/traslados"), pedido);
        assertThat(r).containsEntry("registrados", 1).containsEntry("guiaMovilizacion", "SIG-T");
        var detalle = get(t, "/api/animales/" + v1);
        assertThat((Map<String, Object>) ((List<Map<String, Object>>) detalle.get("eventos")).getFirst().get("datos"))
                .containsEntry("fincaOrigen", "La Guía").containsEntry("fincaDestino", "El Destino")
                .containsEntry("origenId", finca).containsEntry("guiaMovilizacion", "SIG-T");
        var ficha = (Map<String, Object>) detalle.get("animal");
        assertThat(ficha).containsEntry("establecimientoId", destino);
        assertThat((Map<String, Object>) ficha.get("rodeo")).containsEntry("id", rodeo);
        assertThat(getLista(t, ruta("/animales"))).extracting(a -> a.get("identificacion"))
                .containsExactly("V-2", "V-3");
        assertThat(getLista(t, "/api/establecimientos/" + destino + "/animales")).hasSize(2);
        // Reenviar el mismo traslado (sin señal) no duplica; la guía cuenta al trasladado.
        assertThat(post(t, ruta("/traslados"), pedido)).containsEntry("registrados", 0).containsEntry("yaRegistrados", 1);
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("vendidos", 1);

        // El alimento de la finca de origen: V-1 se lleva su parte (los días que estuvo) a la finca nueva.
        double e1 = num(get(t, "/api/animales/" + v1 + "/economia"), "gastosFincaUsd");
        double e2 = num(get(t, "/api/animales/" + v2 + "/economia"), "gastosFincaUsd");
        double e3 = num(get(t, "/api/animales/" + v3 + "/economia"), "gastosFincaUsd");
        assertThat(e1).isPositive();
        assertThat(e1 + e2 + e3).isCloseTo(90.0, org.assertj.core.data.Offset.offset(0.02));
        assertThat(num(get(t, ruta("/economia")), "gastosSinRepartirUsd")).isZero();

        // Anular el traslado lo devuelve a la finca de origen (sin rodeo, como estaba).
        UUID eventoId = UUID.nameUUIDFromBytes((trasladoId + ":" + v1).getBytes(StandardCharsets.UTF_8));
        // Antes, un cambio de rodeo en el destino lo impide.
        String otroRodeo = (String) post(t, "/api/establecimientos/" + destino + "/rodeos",
                Map.of("nombre", "Engorde", "proposito", "CEBA")).get("id");
        var cambio = post(t, "/api/animales/" + v1 + "/eventos",
                Map.of("tipo", "CAMBIO_RODEO", "datos", Map.of("rodeoId", otroRodeo)));
        Map<String, Object> anular = Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", eventoId.toString()));
        assertThat(postFallido(t, "/api/animales/" + v1 + "/eventos", anular)).isEqualTo(HttpStatus.CONFLICT);
        String cambioId = (String) ((List<Map<String, Object>>) cambio.get("eventos")).getFirst().get("id");
        post(t, "/api/animales/" + v1 + "/eventos", Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", cambioId)));
        var vuelto = (Map<String, Object>) post(t, "/api/animales/" + v1 + "/eventos", anular).get("animal");
        assertThat(vuelto).containsEntry("establecimientoId", finca);
        assertThat(vuelto.get("rodeo")).isNull();
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("vendidos", 0);
    }

    @Test
    void trasladoDeUnLoteEntero() {
        String destino = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Destino")).get("id");
        // Compra del lote en la finca de origen: sigue siendo del lote después del traslado.
        post(t, "/api/finanzas/gastos", Map.of("fecha", hoy.minusDays(20).toString(), "establecimientoId", finca,
                "moneda", "USD", "items", List.of(Map.of("descripcion", "Lechones", "categoria", "COMPRA_ANIMALES",
                        "cantidad", 1, "precioUnitario", 1000, "destino", "LOTE", "destinoId", lote))));
        post(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "MORTALIDAD",
                "cantidad", 20, "fecha", Instant.now().minus(15, ChronoUnit.DAYS).toString()));

        // Guía de traslado por 450: el lote tiene 480, no alcanza.
        String corta = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(corta, "SIG-L1", "TRASLADO", hoy.minusDays(12), hoy, null,
                List.of(Map.of("loteId", lote, "cantidad", 450))));
        Instant hace10 = Instant.now().minus(10, ChronoUnit.DAYS);
        String id = UUID.randomUUID().toString();
        Map<String, Object> traslado = new HashMap<>(Map.of("id", id, "tipo", "TRASLADO", "fecha", hace10.toString(),
                "datos", new HashMap<>(Map.of("destinoId", destino, "ubicacion", "Galpón 3", "guiaId", corta))));
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", traslado)).isEqualTo(HttpStatus.CONFLICT);
        // Una guía de venta tampoco.
        String deVenta = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(deVenta, "SIG-L2", "VENTA", hoy.minusDays(12), hoy, null,
                List.of(Map.of("loteId", lote, "cantidad", 480))));
        ((Map<String, Object>) traslado.get("datos")).put("guiaId", deVenta);
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", traslado)).isEqualTo(HttpStatus.BAD_REQUEST);
        // Ya hay un G1-L1 en el destino.
        String otro = UUID.randomUUID().toString();
        post(t, "/api/establecimientos/" + destino + "/lotes", Map.of("id", otro, "codigo", "g1-l1", "especieId", 6,
                "proposito", "ENGORDE", "fechaIngreso", hace10.toString(), "cantidad", 10));
        String guiaId = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(guiaId, "SIG-L3", "TRASLADO", hoy.minusDays(12), hoy, null,
                List.of(Map.of("loteId", lote, "cantidad", 480))));
        ((Map<String, Object>) traslado.get("datos")).put("guiaId", guiaId);
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", traslado)).isEqualTo(HttpStatus.CONFLICT);
        // El otro se vende entero: el código sigue ocupado (los cerrados también cuentan).
        post(t, "/api/lotes/" + otro + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "VENTA",
                "cantidad", 10));
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", traslado)).isEqualTo(HttpStatus.CONFLICT);
        String tercera = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Tercera")).get("id");
        ((Map<String, Object>) traslado.get("datos")).put("destinoId", tercera);

        var ficha = post(t, "/api/lotes/" + lote + "/eventos", traslado);
        var resumen = (Map<String, Object>) ficha.get("lote");
        assertThat(resumen).containsEntry("establecimientoId", tercera).containsEntry("ubicacion", "Galpón 3")
                .containsEntry("cantidadActual", 480);
        Map<String, Object> evento = ((List<Map<String, Object>>) ficha.get("eventos")).getFirst();
        assertThat(evento).containsEntry("tipo", "TRASLADO").containsEntry("cantidad", 480);
        assertThat((Map<String, Object>) evento.get("datos")).containsEntry("fincaOrigen", "La Guía")
                .containsEntry("fincaDestino", "La Tercera").containsEntry("guiaMovilizacion", "SIG-L3");
        assertThat(getLista(t, ruta("/lotes"))).isEmpty();
        assertThat(getLista(t, "/api/establecimientos/" + tercera + "/lotes")).hasSize(1);
        // Reenviar no duplica; la guía cuenta lo movido y queda usada.
        post(t, "/api/lotes/" + lote + "/eventos", traslado);
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("vendidos", 480).containsEntry("estado", "USADA");
        // El costo de la compra sigue en el lote.
        assertThat(num((Map<String, Object>) get(t, "/api/lotes/" + lote).get("economia"), "compraUsd"))
                .isEqualTo(1000.0);
        // Un traslado con fecha anterior al último no se acepta.
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "TRASLADO", "fecha", Instant.now().minus(12, ChronoUnit.DAYS).toString(),
                "datos", Map.of("destinoId", finca)))).isEqualTo(HttpStatus.CONFLICT);
        // Lo que se registra después queda en la finca nueva (las ventas en finanzas, también).
        post(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "VENTA",
                "cantidad", 80, "kg", 200, "datos", Map.of("precioUsd", 400)));
        assertThat(getLista(t, "/api/finanzas/ventas?establecimientoId=" + tercera)).singleElement()
                .satisfies(v -> assertThat(v).containsEntry("cantidad", 80));

        // Anular el traslado lo devuelve a la finca de origen, con su galpón del alta.
        var vuelto = (Map<String, Object>) post(t, "/api/lotes/" + lote + "/eventos", Map.of(
                "id", UUID.randomUUID().toString(), "tipo", "ANULACION", "datos", Map.of("eventoId", id))).get("lote");
        assertThat(vuelto).containsEntry("establecimientoId", finca);
        assertThat(vuelto.get("ubicacion")).isNull();
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("vendidos", 0);
    }

    @Test
    void partirUnLoteYLlevarUnaParteAOtraFinca() {
        String destino = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Destino")).get("id");
        String ev = "/api/lotes/" + lote + "/eventos";
        post(t, ev, Map.of("id", UUID.randomUUID().toString(), "tipo", "PESADA", "kg", 40, "cantidad", 20,
                "fecha", Instant.now().minus(5, ChronoUnit.DAYS).toString()));
        var producto = post(t, "/api/sanidad/productos", Map.of("nombre", "Enrofloxacina", "tipo", "ANTIBIOTICO",
                "unidad", "ml", "retiroCarneDias", 8));
        post(t, ev, Map.of("id", UUID.randomUUID().toString(), "tipo", "TRATAMIENTO",
                "fecha", Instant.now().minus(2, ChronoUnit.DAYS).toString(),
                "datos", Map.of("productoId", producto.get("id"))));
        String guiaId = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(guiaId, "SIG-P1", "TRASLADO", hoy.minusDays(3), hoy, null,
                List.of(Map.of("loteId", lote, "cantidad", 200))));

        String nuevo = UUID.randomUUID().toString();
        String division = "/api/lotes/" + lote + "/division";
        Map<String, Object> pedido = new HashMap<>(Map.of("id", nuevo, "codigo", "G1-L2", "cantidad", 500,
                "destinoId", destino, "guiaId", guiaId, "ubicacion", "Galpón 1"));
        // Entero no: para eso está el traslado. Más de lo que ampara la guía, tampoco.
        assertThat(postFallido(t, division, pedido)).isEqualTo(HttpStatus.BAD_REQUEST);
        pedido.put("cantidad", 250);
        assertThat(postFallido(t, division, pedido)).isEqualTo(HttpStatus.CONFLICT);
        // Por /eventos no entra.
        assertThat(postFallido(t, ev, Map.of("tipo", "DIVISION", "cantidad", 10))).isEqualTo(HttpStatus.BAD_REQUEST);

        pedido.put("cantidad", 200);
        var ficha = post(t, division, pedido);
        var nuevoLote = (Map<String, Object>) ficha.get("lote");
        assertThat(nuevoLote).containsEntry("id", nuevo).containsEntry("establecimientoId", destino)
                .containsEntry("codigo", "G1-L2").containsEntry("cantidadActual", 200)
                .containsEntry("ubicacion", "Galpón 1").containsEntry("estado", "ACTIVO");
        assertThat(num(nuevoLote, "pesoPromedioKg")).isEqualTo(40.0);
        assertThat(nuevoLote.get("retiroCarneHasta")).isEqualTo(hoy.minusDays(2).plusDays(8).toString());
        assertThat(((Number) nuevoLote.get("edadDias")).intValue()).isEqualTo(30);
        // Reenviar no duplica.
        post(t, division, pedido);
        var origen = get(t, "/api/lotes/" + lote);
        assertThat((Map<String, Object>) origen.get("lote")).containsEntry("cantidadActual", 300);
        assertThat((Map<String, Object>) origen.get("indicadores")).containsEntry("separados", 200);
        Map<String, Object> salida = ((List<Map<String, Object>>) origen.get("eventos")).getFirst();
        assertThat(salida).containsEntry("tipo", "DIVISION").containsEntry("cantidad", 200);
        assertThat((Map<String, Object>) salida.get("datos")).containsEntry("guiaMovilizacion", "SIG-P1")
                .containsEntry("fincaDestino", "El Destino").containsEntry("codigoNuevo", "G1-L2");
        assertThat(get(t, "/api/guias/" + guiaId)).containsEntry("vendidos", 200).containsEntry("estado", "USADA");
        assertThat(getLista(t, "/api/establecimientos/" + destino + "/lotes")).hasSize(1);
        // En la misma finca no lleva guía; el código no se repite.
        assertThat(postFallido(t, division, Map.of("id", UUID.randomUUID().toString(), "codigo", "G1-L3",
                "cantidad", 10, "guiaId", guiaId))).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, division, Map.of("id", UUID.randomUUID().toString(), "codigo", "g1-l1",
                "cantidad", 10))).isEqualTo(HttpStatus.CONFLICT);

        // Con registros en el lote nuevo no se anula la división.
        String salidaId = (String) salida.get("id");
        Map<String, Object> anular = Map.of("id", UUID.randomUUID().toString(), "tipo", "ANULACION",
                "datos", Map.of("eventoId", salidaId));
        String muerte = UUID.randomUUID().toString();
        post(t, "/api/lotes/" + nuevo + "/eventos", Map.of("id", muerte, "tipo", "MORTALIDAD", "cantidad", 2));
        assertThat(postFallido(t, ev, anular)).isEqualTo(HttpStatus.CONFLICT);
        // Sin ellos, los animales vuelven y el lote nuevo queda cerrado en cero.
        post(t, "/api/lotes/" + nuevo + "/eventos", Map.of("id", UUID.randomUUID().toString(), "tipo", "ANULACION",
                "datos", Map.of("eventoId", muerte)));
        assertThat(postFallido(t, ev, anular)).isEqualTo(HttpStatus.CONFLICT); // la anulación también cuenta
    }

    @Test
    void anularUnaDivisionDevuelveLosAnimales() {
        String nuevo = UUID.randomUUID().toString();
        post(t, "/api/lotes/" + lote + "/division", Map.of("id", nuevo, "codigo", "G1-L2", "cantidad", 100));
        var origen = get(t, "/api/lotes/" + lote);
        assertThat((Map<String, Object>) origen.get("lote")).containsEntry("cantidadActual", 400);
        String salidaId = (String) ((List<Map<String, Object>>) origen.get("eventos")).getFirst().get("id");

        var vuelto = post(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "ANULACION", "datos", Map.of("eventoId", salidaId)));
        assertThat((Map<String, Object>) vuelto.get("lote")).containsEntry("cantidadActual", 500);
        assertThat((Map<String, Object>) get(t, "/api/lotes/" + nuevo).get("lote"))
                .containsEntry("estado", "CERRADO").containsEntry("cantidadActual", 0);
        assertThat(getLista(t, ruta("/lotes"))).hasSize(1);
    }

    @Test
    void laCuentaPuedeExigirLaGuiaEnLasVentas() {
        // Por defecto no se exige.
        assertThat((Map<String, Object>) get(t, "/api/auth/yo").get("cliente")).containsEntry("exigirGuiaVenta", false);
        var perfil = http.put().uri("/api/auth/ajustes").header("Authorization", "Bearer " + t)
                .body(Map.of("exigirGuiaVenta", true)).retrieve().body(MAPA);
        assertThat((Map<String, Object>) perfil.get("cliente")).containsEntry("exigirGuiaVenta", true);
        // El login lo trae (la app lo guarda con la sesión para pedirlo sin señal).
        assertThat((Map<String, Object>) get(t, "/api/auth/yo").get("cliente")).containsEntry("exigirGuiaVenta", true);

        // Sin guía: 400, en animales, en varios y en lotes.
        String ev = "/api/animales/" + v1 + "/eventos";
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA", "datos", Map.of("precioUsd", 900))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA", "datos", Map.of("guiaMovilizacion", "  "))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, ruta("/ventas-animales"), Map.of("id", UUID.randomUUID().toString(),
                "precioTotalUsd", 1000, "animales", List.of(Map.of("animalId", v2), Map.of("animalId", v3)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        String evLote = "/api/lotes/" + lote + "/eventos";
        assertThat(postFallido(t, evLote, Map.of("tipo", "VENTA", "cantidad", 10))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Con el número escrito o con la guía registrada, sí.
        post(t, ev, Map.of("tipo", "VENTA", "datos", Map.of("guiaMovilizacion", "SIG-MANO")));
        String g = UUID.randomUUID().toString();
        post(t, ruta("/guias"), guia(g, "SIG-L", "VENTA", hoy, hoy.plusDays(3), null,
                List.of(Map.of("loteId", lote, "cantidad", 10))));
        post(t, evLote, ventaLote(g, 10));

        // Solo el ADMIN lo cambia.
        String email = "op+" + UUID.randomUUID() + "@x.ve";
        var inv = post(t, "/api/usuarios", Map.of("nombre", "Operador", "email", email, "rol", "OPERADOR",
                "establecimientoIds", List.of(finca)));
        String op = (String) http.post().uri("/api/auth/login")
                .body(Map.of("email", email, "password", inv.get("claveTemporal"))).retrieve().body(MAPA).get("token");
        assertThat(estado(() -> http.put().uri("/api/auth/ajustes").header("Authorization", "Bearer " + op)
                .body(Map.of("exigirGuiaVenta", false)).retrieve().toBodilessEntity())).isEqualTo(HttpStatus.FORBIDDEN);
    }

    private String ruta(String s) {
        return "/api/establecimientos/" + finca + s;
    }

    private String animal(String ident, Instant ingreso) {
        Map<String, Object> d = new HashMap<>(Map.of("identificacion", ident, "sexo", "M", "origen", "COMPRA",
                "fechaNacimiento", hoy.minusYears(2).toString(), "fechaIngreso", ingreso.toString(), "pesoKg", 420));
        return (String) ((Map<?, ?>) post(t, ruta("/animales"), d).get("animal")).get("id");
    }

    private static Map<String, Object> guia(String id, String numero, String motivo, LocalDate emitida, LocalDate vence,
                                            List<String> animales, List<Map<String, Object>> lotes) {
        Map<String, Object> g = new HashMap<>(Map.of("id", id, "numero", numero, "motivo", motivo,
                "emitida", emitida.toString(), "vence", vence.toString(), "destino", "Frigorífico Los Llanos"));
        if (animales != null) {
            g.put("animalIds", animales);
        }
        if (lotes != null) {
            g.put("lotes", lotes);
        }
        return g;
    }

    private static Map<String, Object> venta(String guiaId, Instant fecha) {
        Map<String, Object> v = new HashMap<>(Map.of("tipo", "VENTA", "pesoKg", 450,
                "datos", Map.of("precioUsd", 900, "comprador", "Frigorífico", "guiaId", guiaId)));
        if (fecha != null) {
            v.put("fecha", fecha.toString());
        }
        return v;
    }

    private static Map<String, Object> ventaLote(String guiaId, int cantidad) {
        return Map.of("tipo", "VENTA", "cantidad", cantidad, "kg", cantidad * 2.5,
                "datos", Map.of("precioUsd", cantidad * 3, "guiaId", guiaId));
    }

    private static HttpStatus estado(Runnable r) {
        try {
            r.run();
        } catch (org.springframework.web.client.HttpClientErrorException e) {
            return HttpStatus.valueOf(e.getStatusCode().value());
        }
        throw new AssertionError("Se esperaba un error HTTP");
    }

    private static double num(Map<?, ?> m, String k) {
        return ((Number) m.get(k)).doubleValue();
    }
}
