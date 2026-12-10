package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.tuempresa.agro.IntegracionBase;

class ReproduccionPorcinaIntegracionTest extends IntegracionBase {

    private static String hace(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> m(Object v) {
        return (Map<String, Object>) v;
    }

    private static double num(Object v) {
        return ((Number) v).doubleValue();
    }

    @Test
    void cicloDeUnaCerdaConDesteteALoteYVentaAlDestete() {
        String t = tokenNuevoCliente("Granja Cochinos");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Porqueriza")).get("id");
        String animales = "/api/establecimientos/" + finca + "/animales";

        var verraco = post(t, animales, Map.of("identificacion", "VR-1", "sexo", "M", "especieId", 2,
                "origen", "COMPRA", "fechaIngreso", hace(400), "costoInicialUsd", 450));
        assertThat(m(verraco.get("animal")).get("categoriaEtiqueta")).isEqualTo("Verraco");
        String verracoId = (String) m(verraco.get("animal")).get("id");

        var cerda = post(t, animales, Map.of("identificacion", "C-7", "sexo", "H", "especieId", 2,
                "origen", "COMPRA", "fechaIngreso", hace(380), "partosPrevios", 2));
        String cerdaId = (String) m(cerda.get("animal")).get("id");
        assertThat(m(cerda.get("animal")).get("categoriaEtiqueta")).isEqualTo("Cerda");
        String ev = "/api/animales/" + cerdaId + "/eventos";

        // Primer ciclo: monta (dos servicios del mismo celo), parto y destete a un lote nuevo.
        post(t, ev, Map.of("tipo", "SERVICIO", "fecha", hace(300),
                "datos", Map.of("tipoServicio", "MONTA", "toroId", verracoId)));
        post(t, ev, Map.of("tipo", "SERVICIO", "fecha", hace(299), "datos", Map.of("tipoServicio", "IA")));
        // Un cerdo sin vivos en el parto no vale.
        assertThat(postFallido(t, ev, Map.of("tipo", "PARTO", "fecha", hace(186)))).isEqualTo(HttpStatus.BAD_REQUEST);
        post(t, ev, Map.of("tipo", "PARTO", "fecha", hace(186), "datos",
                Map.of("nacidosVivos", 12, "nacidosMuertos", 1, "momificados", 1, "pesoCamadaKg", 16.8)));
        // Con la camada al pie no puede volver a parir.
        assertThat(postFallido(t, ev, Map.of("tipo", "PARTO", "fecha", hace(180),
                "datos", Map.of("nacidosVivos", 3)))).isEqualTo(HttpStatus.CONFLICT);

        String destete1 = UUID.randomUUID().toString();
        var d = post(t, ev, Map.of("id", destete1, "tipo", "DESTETE_CAMADA", "fecha", hace(162), "datos",
                Map.of("destetados", 11, "pesoPromedioKg", 6.5, "codigoLote", "L-ENG-1", "ubicacion", "Corral 3")));
        // Reintento sin señal: no crea otro lote.
        post(t, ev, Map.of("id", destete1, "tipo", "DESTETE_CAMADA", "fecha", hace(162), "datos",
                Map.of("destetados", 11, "codigoLote", "L-ENG-1")));
        List<Map<String, Object>> lotes = getLista(t, "/api/establecimientos/" + finca + "/lotes");
        assertThat(lotes).singleElement().satisfies(l -> {
            assertThat(l.get("codigo")).isEqualTo("L-ENG-1");
            assertThat(l.get("cantidadActual")).isEqualTo(11);
            assertThat(l.get("proposito")).isEqualTo("LEVANTE");
            assertThat(l.get("edadDias")).isEqualTo(186);
        });
        String loteId = (String) lotes.getFirst().get("id");
        assertThat(m(d.get("reproduccion")).get("diasDesdeDestete")).isEqualTo(162);

        // Segundo ciclo: repite celo, pare y la camada entra al lote abierto (se suma).
        post(t, ev, Map.of("tipo", "SERVICIO", "fecha", hace(157), "datos", Map.of("tipoServicio", "IA")));
        post(t, ev, Map.of("tipo", "SERVICIO", "fecha", hace(136), "datos", Map.of("tipoServicio", "IA")));
        post(t, ev, Map.of("tipo", "PARTO", "fecha", hace(22), "datos", Map.of("nacidosVivos", 10)));
        d = get(t, "/api/animales/" + cerdaId);
        var rep = m(d.get("reproduccion"));
        assertThat(rep.get("camadaAlPie")).isEqualTo(10);
        assertThat(rep.get("diasLactancia")).isEqualTo(22);
        assertThat(rep.get("intervaloDesteteServicio")).isEqualTo(5);
        assertThat(rep.get("intervaloPartosDias")).isEqualTo(164);
        assertThat(num(rep.get("promedioNacidosVivos"))).isEqualTo(11.0);
        assertThat(num(rep.get("promedioNacidosTotales"))).isEqualTo(12.0);
        assertThat(num(rep.get("promedioDestetados"))).isEqualTo(11.0);
        assertThat(num(rep.get("mortalidadLactanciaPct"))).isEqualTo(8.3); // 1 de 12

        String destete2 = UUID.randomUUID().toString();
        post(t, ev, Map.of("id", destete2, "tipo", "DESTETE_CAMADA", "fecha", hace(1),
                "datos", Map.of("destetados", 9, "pesoPromedioKg", 7, "loteId", loteId)));
        var lote = m(get(t, "/api/lotes/" + loteId).get("lote"));
        assertThat(lote.get("cantidadActual")).isEqualTo(20);
        // La entrada no se anula desde el lote, sino desde la cerda.
        var hist = (List<Map<String, Object>>) get(t, "/api/lotes/" + loteId).get("eventos");
        String incorporacion = (String) hist.stream().filter(e -> "INCORPORACION".equals(e.get("tipo")))
                .findFirst().orElseThrow().get("id");
        assertThat(postFallido(t, "/api/lotes/" + loteId + "/eventos", Map.of("tipo", "ANULACION",
                "datos", Map.of("eventoId", incorporacion)))).isEqualTo(HttpStatus.BAD_REQUEST);
        // El primer destete ya no se anula: la cerda volvió a parir.
        assertThat(postFallido(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", destete1))))
                .isEqualTo(HttpStatus.CONFLICT);
        post(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", destete2)));
        assertThat(m(get(t, "/api/lotes/" + loteId).get("lote")).get("cantidadActual")).isEqualTo(11);
    }

    @Test
    void lechonesVendidosAlDesteteYReglas() {
        String t = tokenNuevoCliente("Granja Lechones");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Maternidad")).get("id");
        String animales = "/api/establecimientos/" + finca + "/animales";
        var cerda = post(t, animales, Map.of("identificacion", "C-1", "sexo", "H", "especieId", 2,
                "origen", "COMPRA", "fechaIngreso", hace(200)));
        String cerdaId = (String) m(cerda.get("animal")).get("id");
        String ev = "/api/animales/" + cerdaId + "/eventos";

        // Sin camada no hay destete; una vaca no desteta camadas.
        assertThat(postFallido(t, ev, Map.of("tipo", "DESTETE_CAMADA", "datos", Map.of("destetados", 3))))
                .isEqualTo(HttpStatus.CONFLICT);
        var vaca = post(t, animales, Map.of("identificacion", "V-1", "sexo", "H", "origen", "COMPRA"));
        assertThat(postFallido(t, "/api/animales/" + m(vaca.get("animal")).get("id") + "/eventos",
                Map.of("tipo", "DESTETE_CAMADA", "datos", Map.of("destetados", 3)))).isEqualTo(HttpStatus.BAD_REQUEST);

        post(t, ev, Map.of("tipo", "SERVICIO", "fecha", hace(150)));
        var d = get(t, "/api/animales/" + cerdaId);
        assertThat(m(d.get("reproduccion")).get("partoProbable"))
                .isEqualTo(LocalDate.now(AnimalService.ZONA).minusDays(150).plusDays(114).toString());
        post(t, ev, Map.of("tipo", "PARTO", "fecha", hace(30), "datos", Map.of("nacidosVivos", 8)));

        String destete = UUID.randomUUID().toString();
        post(t, ev, Map.of("id", destete, "tipo", "DESTETE_CAMADA", "fecha", hace(2), "datos",
                Map.of("destetados", 8, "pesoPromedioKg", 7.5, "precioUsd", 400, "comprador", "Vecino")));
        // Se vendió desde un lote cerrado, y la venta sale en finanzas.
        assertThat(getLista(t, "/api/establecimientos/" + finca + "/lotes")).isEmpty();
        var lotes = getLista(t, "/api/establecimientos/" + finca + "/lotes?incluirCerrados=true");
        assertThat(lotes).singleElement().satisfies(l -> assertThat(l.get("codigo")).isEqualTo(
                "C-1-" + LocalDate.now(AnimalService.ZONA).minusDays(2).toString().replace("-", "")));
        assertThat(getLista(t, "/api/finanzas/ventas?establecimientoId=" + finca)).singleElement().satisfies(v -> {
            assertThat(v.get("tipo")).isEqualTo("LOTE");
            assertThat(num(v.get("precioUsd"))).isEqualTo(400.0);
            assertThat(v.get("cantidad")).isEqualTo(8);
        });
        // Con la venta hecha, el destete no se anula hasta anular la venta en el lote.
        assertThat(postFallido(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", destete))))
                .isEqualTo(HttpStatus.CONFLICT);
    }
}
