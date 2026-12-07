package com.tuempresa.agro.finanzas;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.tuempresa.agro.IntegracionBase;

/** Notas de entrega (no fiscales) sobre ventas registradas. */
class NotasEntregaIntegracionTest extends IntegracionBase {

    @Test
    @SuppressWarnings("unchecked")
    void notaDeEntregaNumeradaConVentasDeAnimalesYLotes() {
        String t = tokenNuevoCliente("Hato Notas");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Ceiba")).get("id");
        String otra = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Paso")).get("id");
        String comprador = (String) post(t, "/api/contactos", Map.of(
                "tipo", "CLIENTE", "nombre", "Carnicería Don Pepe", "rif", "V123456789")).get("id");

        String t1 = animal(t, finca, "T-1");
        String t2 = animal(t, finca, "T-2");
        String t3 = animal(t, otra, "T-3");
        String v1 = UUID.randomUUID().toString();
        String v2 = UUID.randomUUID().toString();
        String v3 = UUID.randomUUID().toString();
        post(t, "/api/animales/" + t1 + "/eventos", Map.of("id", v1, "tipo", "VENTA", "pesoKg", 480,
                "datos", Map.of("precioUsd", 1100, "comprador", "Don Pepe")));
        post(t, "/api/animales/" + t2 + "/eventos", Map.of("id", v2, "tipo", "VENTA",
                "datos", Map.of("comprador", "Don Pepe")));                         // sin precio
        post(t, "/api/animales/" + t3 + "/eventos", Map.of("id", v3, "tipo", "VENTA",
                "datos", Map.of("precioUsd", 900)));

        String loteId = UUID.randomUUID().toString();
        post(t, "/api/establecimientos/" + finca + "/lotes", Map.of("id", loteId, "codigo", "C-1", "especieId", 2,
                "proposito", "ENGORDE", "fechaIngreso", java.time.Instant.now().minus(java.time.Duration.ofDays(90)).toString(),
                "cantidad", 20, "pesoPromedioKg", 25));
        String vl = UUID.randomUUID().toString();
        post(t, "/api/lotes/" + loteId + "/eventos", Map.of("id", vl, "tipo", "VENTA", "cantidad", 5, "kg", 450,
                "datos", Map.of("precioUsd", 600)));

        String nota = UUID.randomUUID().toString();
        Map<String, Object> pedido = Map.of("id", nota, "establecimientoId", finca, "contactoId", comprador,
                "tasaBcv", 50, "eventoIds", List.of(v1, vl), "direccion", "Calabozo, Guárico");

        // Sin precio, de otra finca o inexistente: 400.
        assertThat(postFallido(t, "/api/finanzas/notas", Map.of("id", UUID.randomUUID().toString(),
                "establecimientoId", finca, "contactoId", comprador, "eventoIds", List.of(v2))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, "/api/finanzas/notas", Map.of("id", UUID.randomUUID().toString(),
                "establecimientoId", finca, "contactoId", comprador, "eventoIds", List.of(v1, v3))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, "/api/finanzas/notas", Map.of("id", UUID.randomUUID().toString(),
                "establecimientoId", finca, "contactoId", comprador,
                "eventoIds", List.of(UUID.randomUUID().toString()))))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        Map<String, Object> n = post(t, "/api/finanzas/notas", pedido);
        assertThat(n.get("numero")).isEqualTo("NE-000001");
        assertThat(n.get("estado")).isEqualTo("EMITIDA");
        assertThat(n.get("emisor")).isEqualTo("Hato Notas");
        assertThat(n.get("finca")).isEqualTo("La Ceiba");
        assertThat(n.get("receptor")).isEqualTo("Carnicería Don Pepe");
        assertThat(n.get("receptorRif")).isEqualTo("V-12345678-9");
        assertThat(n.get("receptorDireccion")).isEqualTo("Calabozo, Guárico");
        assertThat(num(n, "totalUsd")).isEqualTo(1700.0);
        assertThat(num(n, "totalBs")).isEqualTo(85000.0);
        List<Map<String, Object>> lineas = (List<Map<String, Object>>) n.get("lineas");
        assertThat(lineas).extracting(l -> l.get("descripcion"))
                .containsExactlyInAnyOrder("Animal T-1 · 480 kg", "Lote C-1: 5 animales · 450 kg");

        // Reenviar la misma nota no crea otra; la venta ya usada no entra en otra nota.
        assertThat(post(t, "/api/finanzas/notas", pedido).get("numero")).isEqualTo("NE-000001");
        assertThat(postFallido(t, "/api/finanzas/notas", Map.of("id", UUID.randomUUID().toString(),
                "establecimientoId", finca, "contactoId", comprador, "eventoIds", List.of(v1))))
                .isEqualTo(HttpStatus.CONFLICT);

        // Las ventas muestran su nota.
        List<Map<String, Object>> ventas = getLista(t, "/api/finanzas/ventas?establecimientoId=" + finca);
        assertThat(ventas).filteredOn(v -> v1.equals(v.get("eventoId")))
                .singleElement().satisfies(v -> assertThat(v.get("notaNumero")).isEqualTo("NE-000001"));
        assertThat(ventas).filteredOn(v -> v2.equals(v.get("eventoId")))
                .singleElement().satisfies(v -> assertThat(v.get("notaId")).isNull());

        // Con nota vigente la venta no se anula.
        assertThat(postFallido(t, "/api/animales/" + t1 + "/eventos", Map.of("tipo", "ANULACION",
                "datos", Map.of("eventoId", v1)))).isEqualTo(HttpStatus.CONFLICT);
        assertThat(postFallido(t, "/api/lotes/" + loteId + "/eventos", Map.of("tipo", "ANULACION",
                "datos", Map.of("eventoId", vl)))).isEqualTo(HttpStatus.CONFLICT);

        // Anulada la nota, las ventas quedan libres para otra (con el número siguiente).
        Map<String, Object> anulada = post(t, "/api/finanzas/notas/" + nota + "/anular",
                Map.of("motivo", "Faltó un animal"));
        assertThat(anulada.get("estado")).isEqualTo("ANULADA");
        assertThat(postFallido(t, "/api/finanzas/notas/" + nota + "/anular", Map.of("motivo", "otra vez")))
                .isEqualTo(HttpStatus.CONFLICT);
        Map<String, Object> segunda = post(t, "/api/finanzas/notas", Map.of("id", UUID.randomUUID().toString(),
                "establecimientoId", finca, "contactoId", comprador, "eventoIds", List.of(v1)));
        assertThat(segunda.get("numero")).isEqualTo("NE-000002");
        assertThat(segunda.get("totalBs")).isNull();

        assertThat(getLista(t, "/api/finanzas/notas")).extracting(x -> x.get("numero"))
                .containsExactly("NE-000002");
        assertThat(getLista(t, "/api/finanzas/notas?incluirAnuladas=true")).extracting(x -> x.get("numero"))
                .containsExactly("NE-000002", "NE-000001");

        // Otro cliente no la ve y numera desde 1.
        String ajeno = tokenNuevoCliente("Otro Hato");
        assertThat(getFallido(ajeno, "/api/finanzas/notas/" + nota)).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(getLista(ajeno, "/api/finanzas/notas")).isEmpty();
    }

    private String animal(String t, String finca, String arete) {
        Map<String, Object> a = post(t, "/api/establecimientos/" + finca + "/animales",
                Map.of("identificacion", arete, "sexo", "M", "origen", "COMPRA"));
        return (String) ((Map<?, ?>) a.get("animal")).get("id");
    }

    private static double num(Map<String, Object> m, String clave) {
        return ((Number) m.get(clave)).doubleValue();
    }
}
