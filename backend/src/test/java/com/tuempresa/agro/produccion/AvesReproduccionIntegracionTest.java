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

class AvesReproduccionIntegracionTest extends IntegracionBase {

    private static String hace(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> m(Object v) {
        return (Map<String, Object>) v;
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> l(Object v) {
        return (List<Map<String, Object>>) v;
    }

    private static double num(Object v) {
        return ((Number) v).doubleValue();
    }

    private static String id(Map<String, Object> detalle) {
        return (String) m(detalle.get("lote")).get("id");
    }

    @Test
    void reproductorasConIncubadoraYNacidosAUnLoteNuevo() {
        String t = tokenNuevoCliente("Granja Avícola");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Clueca")).get("id");
        String lotes = "/api/establecimientos/" + finca + "/lotes";

        // Sin gallos no hay huevo fértil: la postura comercial no lleva machos.
        assertThat(postFallido(t, lotes, Map.of("codigo", "P-1", "especieId", 5, "proposito", "POSTURA",
                "cantidad", 50, "machos", 5))).isEqualTo(HttpStatus.BAD_REQUEST);
        // Los cerdos no son de patio.
        assertThat(postFallido(t, lotes, Map.of("codigo", "C-1", "especieId", 2, "proposito", "PATIO",
                "cantidad", 5))).isEqualTo(HttpStatus.BAD_REQUEST);

        var rep = post(t, lotes, Map.of("codigo", "REP-1", "especieId", 6, "proposito", "REPRODUCTORAS",
                "cantidad", 110, "machos", 10, "fechaIngreso", hace(60), "edadIngresoDias", 170));
        String repId = id(rep);
        assertThat(m(rep.get("indicadores")).get("machos")).isEqualTo(10);
        assertThat(m(rep.get("indicadores")).get("hembras")).isEqualTo(100);
        String ev = "/api/lotes/" + repId + "/eventos";

        // Más para incubar que los sanos: no.
        assertThat(postFallido(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(30), "cantidad", 90,
                "datos", Map.of("rotos", 2, "incubables", 89)))).isEqualTo(HttpStatus.BAD_REQUEST);
        var d = post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(30), "cantidad", 90,
                "datos", Map.of("rotos", 2, "incubables", 80)));
        assertThat(num(m(d.get("indicadores")).get("huevosIncubables"))).isEqualTo(80);
        assertThat(num(m(d.get("indicadores")).get("huevosEnExistencia"))).isEqualTo(8); // de mesa

        d = post(t, ev, Map.of("tipo", "MORTALIDAD", "fecha", hace(28), "cantidad", 2, "datos", Map.of("machos", 1)));
        assertThat(m(d.get("indicadores")).get("machos")).isEqualTo(9);
        assertThat(m(d.get("indicadores")).get("hembras")).isEqualTo(99);
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA", "fecha", hace(27), "cantidad", 10,
                "datos", Map.of("machos", 10)))).isEqualTo(HttpStatus.BAD_REQUEST); // quedan 9 gallos

        // No se incuban más de los apartados.
        assertThat(postFallido(t, ev, Map.of("tipo", "INCUBACION", "fecha", hace(25), "cantidad", 100,
                "datos", Map.of("metodo", "INCUBADORA")))).isEqualTo(HttpStatus.BAD_REQUEST);
        String inc = UUID.randomUUID().toString();
        d = post(t, ev, Map.of("id", inc, "tipo", "INCUBACION", "fecha", hace(25), "cantidad", 80,
                "datos", Map.of("metodo", "INCUBADORA")));
        assertThat(num(m(d.get("indicadores")).get("huevosIncubables"))).isEqualTo(0);
        var incubacion = l(d.get("incubaciones")).getFirst();
        LocalDate puesta = Instant.parse(incubacion.get("fecha").toString()).atZone(AnimalService.ZONA).toLocalDate();
        assertThat(incubacion.get("eclosionProbable")).isEqualTo(puesta.plusDays(21).toString());
        assertThat(incubacion.get("nacidos")).isNull();

        // Nacen 68 de 80 (8 infértiles) y pasan a un lote nuevo de engorde.
        String ecl = UUID.randomUUID().toString();
        d = post(t, ev, Map.of("id", ecl, "tipo", "ECLOSION", "fecha", hace(4), "cantidad", 68,
                "datos", Map.of("incubacionId", inc, "infertiles", 8, "proposito", "ENGORDE",
                        "codigoLote", "POLL-1", "pesoPromedioKg", 0.042)));
        incubacion = l(d.get("incubaciones")).getFirst();
        assertThat(incubacion.get("nacidos")).isEqualTo(68);
        assertThat(num(incubacion.get("nacimientoPct"))).isEqualTo(85.0);
        assertThat(num(incubacion.get("fertilidadPct"))).isEqualTo(90.0);
        assertThat(incubacion.get("loteCodigo")).isEqualTo("POLL-1");
        assertThat(num(m(d.get("indicadores")).get("nacimientoPct"))).isEqualTo(85.0);
        String pollId = (String) incubacion.get("loteId");
        // Reenviar no duplica; otro nacimiento de la misma incubación sí choca.
        post(t, ev, Map.of("id", ecl, "tipo", "ECLOSION", "fecha", hace(4), "cantidad", 68,
                "datos", Map.of("incubacionId", inc)));
        assertThat(postFallido(t, ev, Map.of("tipo", "ECLOSION", "fecha", hace(3), "cantidad", 5,
                "datos", Map.of("incubacionId", inc)))).isEqualTo(HttpStatus.CONFLICT);

        var poll = get(t, "/api/lotes/" + pollId);
        assertThat(m(poll.get("lote")).get("cantidadActual")).isEqualTo(68);
        assertThat(m(poll.get("lote")).get("proposito")).isEqualTo("ENGORDE");
        assertThat(m(poll.get("lote")).get("edadDias")).isEqualTo(4);
        assertThat((List<?>) m(poll.get("economia")).get("avisos"))
                .anyMatch(a -> a.toString().startsWith("Nacidos en la granja (lote REP-1)"));

        // La incubación no se anula con su nacimiento vigente; el nacimiento sí, y el lote nuevo queda en cero.
        assertThat(postFallido(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", inc))))
                .isEqualTo(HttpStatus.CONFLICT);
        d = post(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", ecl)));
        assertThat(l(d.get("incubaciones")).getFirst().get("nacidos")).isNull();
        poll = get(t, "/api/lotes/" + pollId);
        assertThat(m(poll.get("lote")).get("cantidadActual")).isEqualTo(0);
        assertThat(m(poll.get("lote")).get("estado")).isEqualTo("CERRADO");
    }

    @Test
    void patioCriolloConCluecaHuevosCompradosYVentaAlNacer() {
        String t = tokenNuevoCliente("Conuco");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "El Patio")).get("id");
        var patio = post(t, "/api/establecimientos/" + finca + "/lotes", Map.of("codigo", "PATIO",
                "especieId", 5, "proposito", "PATIO", "cantidad", 12, "machos", 1, "fechaIngreso", hace(90)));
        String patioId = id(patio);
        String ev = "/api/lotes/" + patioId + "/eventos";

        post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(30), "cantidad", 16,
                "datos", Map.of("incubables", 10)));
        // Huevos de mesa del patio: se venden.
        post(t, ev, Map.of("tipo", "VENTA_HUEVOS", "fecha", hace(29), "cantidad", 6,
                "datos", Map.of("precioUsd", 1.5, "comprador", "Vecina")));
        assertThat(postFallido(t, ev, Map.of("tipo", "INCUBACION", "fecha", hace(22), "cantidad", 10,
                "datos", Map.of("metodo", "INCUBADORA", "cluecas", 1)))).isEqualTo(HttpStatus.BAD_REQUEST);
        String inc = UUID.randomUUID().toString();
        post(t, ev, Map.of("id", inc, "tipo", "INCUBACION", "fecha", hace(22), "cantidad", 10,
                "datos", Map.of("metodo", "CLUECA", "cluecas", 1)));

        // Los pollitos se quedan con la clueca en el mismo lote.
        var d = post(t, ev, Map.of("tipo", "ECLOSION", "fecha", hace(1), "cantidad", 8,
                "datos", Map.of("incubacionId", inc, "loteId", patioId)));
        assertThat(m(d.get("lote")).get("cantidadActual")).isEqualTo(20);
        assertThat(m(d.get("indicadores")).get("machos")).isEqualTo(1);
        assertThat(num(m(d.get("indicadores")).get("nacimientoPct"))).isEqualTo(80.0);
        String entrada = l(d.get("eventos")).stream().filter(e -> "INCORPORACION".equals(e.get("tipo")))
                .map(e -> (String) e.get("id")).findFirst().orElseThrow();
        assertThat(postFallido(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", entrada))))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // Huevos fértiles comprados: no salen de los apartados. Los nacidos se venden al nacer.
        String inc2 = UUID.randomUUID().toString();
        post(t, ev, Map.of("id", inc2, "tipo", "INCUBACION", "fecha", hace(23), "cantidad", 30,
                "datos", Map.of("metodo", "INCUBADORA", "comprados", true)));
        String ecl2 = UUID.randomUUID().toString();
        d = post(t, ev, Map.of("id", ecl2, "tipo", "ECLOSION", "fecha", hace(1), "cantidad", 25,
                "datos", Map.of("incubacionId", inc2, "precioUsd", 30, "comprador", "Agropecuaria")));
        var vendida = l(d.get("incubaciones")).stream().filter(i -> inc2.equals(i.get("id"))).findFirst().orElseThrow();
        assertThat(vendida.get("vendidos")).isEqualTo(true);
        assertThat(vendida.get("loteCodigo").toString()).startsWith("PATIO-N");
        var nuevo = get(t, "/api/lotes/" + vendida.get("loteId"));
        assertThat(m(nuevo.get("lote")).get("estado")).isEqualTo("CERRADO");
        assertThat(m(nuevo.get("indicadores")).get("vendidos")).isEqualTo(25);
        // Con la venta registrada, el nacimiento no se anula.
        assertThat(postFallido(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", ecl2))))
                .isEqualTo(HttpStatus.CONFLICT);
    }
}
