package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.tuempresa.agro.IntegracionBase;

class LotesIntegracionTest extends IntegracionBase {

    private static String hace(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> lote(Map<String, Object> detalle) {
        return (Map<String, Object>) detalle.get("lote");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> ind(Map<String, Object> detalle) {
        return (Map<String, Object>) detalle.get("indicadores");
    }

    private static double num(Object v) {
        return ((Number) v).doubleValue();
    }

    @Test
    void parvadaDeEngordeConMortalidadAlimentoPesadaYVenta() {
        String t = tokenNuevoCliente("Granja Pollos");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Galpones")).get("id");

        String loteId = UUID.randomUUID().toString();
        var alta = Map.<String, Object>of("id", loteId, "codigo", "G1-L14", "especieId", 6, "proposito", "ENGORDE",
                "ubicacion", "Galpón 1", "fechaIngreso", hace(35), "edadIngresoDias", 1, "cantidad", 1000,
                "pesoPromedioKg", 0.045);
        var d = post(t, "/api/establecimientos/" + finca + "/lotes", alta);
        assertThat(lote(d).get("cantidadActual")).isEqualTo(1000);
        assertThat(lote(d).get("edadDias")).isEqualTo(36);
        // Reintento del alta (sin señal): no duplica.
        post(t, "/api/establecimientos/" + finca + "/lotes", alta);
        assertThat(getLista(t, "/api/establecimientos/" + finca + "/lotes")).hasSize(1);

        String ev = "/api/lotes/" + loteId + "/eventos";
        String muerte = UUID.randomUUID().toString();
        post(t, ev, Map.of("id", muerte, "tipo", "MORTALIDAD", "fecha", hace(30), "cantidad", 20,
                "datos", Map.of("causa", "Calor")));
        post(t, ev, Map.of("id", muerte, "tipo", "MORTALIDAD", "fecha", hace(30), "cantidad", 20)); // reintento
        post(t, ev, Map.of("tipo", "ALIMENTO", "fecha", hace(20), "kg", 1500, "datos", Map.of("alimento", "Iniciador")));
        post(t, ev, Map.of("tipo", "ALIMENTO", "fecha", hace(5), "kg", 2000));
        d = post(t, ev, Map.of("tipo", "PESADA", "fecha", hace(1), "kg", 2.2, "cantidad", 50));

        assertThat(lote(d).get("cantidadActual")).isEqualTo(980);
        assertThat(num(lote(d).get("mortalidadPct"))).isEqualTo(2.0);
        // 3500 kg ÷ (980 × 2,2 − 1000 × 0,045) = 3500 ÷ 2111 ≈ 1,66
        assertThat(num(ind(d).get("conversion"))).isEqualTo(1.66);
        assertThat(num(ind(d).get("gananciaDiariaG"))).isEqualTo(63.4); // (2,2 − 0,045) kg en 34 días

        // No pueden salir más de los que hay.
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA", "cantidad", 981))).isEqualTo(HttpStatus.BAD_REQUEST);
        // Huevos solo en postura; pesada sin kg no vale.
        assertThat(postFallido(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "cantidad", 10)))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, ev, Map.of("tipo", "PESADA"))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Anular la mortalidad devuelve los animales.
        d = post(t, ev, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", muerte)));
        assertThat(lote(d).get("cantidadActual")).isEqualTo(1000);
        post(t, ev, Map.of("tipo", "MORTALIDAD", "fecha", hace(30), "cantidad", 20));

        // Venta total: el lote se cierra solo y no admite más registros.
        d = post(t, ev, Map.of("tipo", "VENTA", "cantidad", 980, "kg", 2205,
                "datos", Map.of("precioUsd", 3300, "comprador", "Beneficiadora")));
        assertThat(lote(d).get("estado")).isEqualTo("CERRADO");
        assertThat(num(ind(d).get("kgVendidos"))).isEqualTo(2205.0);
        assertThat(postFallido(t, ev, Map.of("tipo", "ALIMENTO", "kg", 10))).isEqualTo(HttpStatus.CONFLICT);
        assertThat(getLista(t, "/api/establecimientos/" + finca + "/lotes")).isEmpty();
        assertThat(getLista(t, "/api/establecimientos/" + finca + "/lotes?incluirCerrados=true")).hasSize(1);
    }

    @Test
    void lotesDePosturaYReglasDeEspecie() {
        String t = tokenNuevoCliente("Granja Huevos");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Ponedoras")).get("id");
        String base = "/api/establecimientos/" + finca + "/lotes";

        // Bovinos no van por lote; ponedoras no son de engorde.
        assertThat(postFallido(t, base, Map.of("codigo", "X", "especieId", 1, "proposito", "ENGORDE", "cantidad", 5)))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, base, Map.of("codigo", "X", "especieId", 5, "proposito", "ENGORDE", "cantidad", 5)))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        var d = post(t, base, Map.of("codigo", "P-1", "especieId", 5, "proposito", "POSTURA", "cantidad", 500,
                "edadIngresoDias", 140, "fechaIngreso", hace(10)));
        String id = (String) lote(d).get("id");
        assertThat(postFallido(t, base, Map.of("codigo", "p-1", "especieId", 5, "proposito", "POSTURA", "cantidad", 5)))
                .isEqualTo(HttpStatus.CONFLICT);

        String ev = "/api/lotes/" + id + "/eventos";
        for (int dia = 6; dia >= 0; dia--) {
            post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(dia), "cantidad", 400));
        }
        d = post(t, ev, Map.of("tipo", "ALIMENTO", "fecha", hace(0), "kg", 385));
        assertThat(num(ind(d).get("posturaPct"))).isEqualTo(80.0); // 2800 ÷ (500 × 7)
        assertThat(ind(d).get("huevos7Dias")).isEqualTo(2800);
        assertThat(num(ind(d).get("consumoGDia"))).isEqualTo(110.0); // 385 kg ÷ (500 × 7)

        // Medicamento del botiquín: retiro y costo; mientras dure no se vende.
        var producto = post(t, "/api/sanidad/productos", Map.of("nombre", "Enrofloxacina", "tipo", "ANTIBIOTICO",
                "unidad", "ml", "retiroCarneDias", 8, "costoUnidadUsd", 0.05));
        d = post(t, ev, Map.of("tipo", "TRATAMIENTO", "datos", Map.of("productoId", producto.get("id"), "dosis", 200,
                "retiroCarneHasta", "2000-01-01")));
        @SuppressWarnings("unchecked")
        var ultimo = ((List<Map<String, Object>>) d.get("eventos")).getFirst();
        @SuppressWarnings("unchecked")
        var datos = (Map<String, Object>) ultimo.get("datos");
        assertThat(datos.get("producto")).isEqualTo("Enrofloxacina");
        assertThat(num(datos.get("costoUsd"))).isEqualTo(10.0);
        assertThat(lote(d).get("retiroCarneHasta")).isNotNull();
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA", "cantidad", 50))).isEqualTo(HttpStatus.CONFLICT);
        // Una venta de antes del tratamiento (cargada tarde) sí.
        d = post(t, ev, Map.of("tipo", "VENTA", "fecha", hace(2), "cantidad", 50));
        assertThat(lote(d).get("cantidadActual")).isEqualTo(450);
        assertThat(postFallido(t, ev, Map.of("tipo", "DESCARTE"))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Otro cliente no ve el lote.
        String ajeno = tokenNuevoCliente("Vecino");
        assertThat(postFallido(ajeno, ev, Map.of("tipo", "MORTALIDAD", "cantidad", 1))).isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void retiroDeHuevoEnLosTratamientos() {
        String t = tokenNuevoCliente("Granja Retiro");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Ponedoras")).get("id");
        var d = post(t, "/api/establecimientos/" + finca + "/lotes", Map.of("codigo", "P-2", "especieId", 5,
                "proposito", "POSTURA", "cantidad", 500, "edadIngresoDias", 150, "fechaIngreso", hace(20)));
        String ev = "/api/lotes/" + lote(d).get("id") + "/eventos";

        var producto = post(t, "/api/sanidad/productos", Map.of("nombre", "Tilosina", "tipo", "ANTIBIOTICO",
                "retiroHuevoDias", 7));
        assertThat(producto.get("retiroHuevoDias")).isEqualTo(7);

        post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(15), "cantidad", 300));
        d = post(t, ev, Map.of("tipo", "TRATAMIENTO", "fecha", hace(12), "datos", Map.of("productoId", producto.get("id"),
                "retiroHuevoHasta", "2000-01-01")));
        @SuppressWarnings("unchecked")
        var datos = (Map<String, Object>) ((List<Map<String, Object>>) d.get("eventos")).getFirst().get("datos");
        String hasta = (String) datos.get("retiroHuevoHasta"); // lo calcula el backend: aplicación + 7 días
        assertThat(hasta).isEqualTo(Instant.parse(hace(12)).atZone(AnimalService.ZONA).toLocalDate().plusDays(7)
                .toString());
        assertThat(lote(d).get("retiroHuevoHasta")).isNull(); // ya pasó
        assertThat(lote(d).get("retiroCarneHasta")).isNull(); // el producto no tiene retiro de carne

        // Los recogidos durante el retiro no se venden: se descartan.
        post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(10), "cantidad", 200));
        d = post(t, ev, Map.of("tipo", "PRODUCCION_HUEVOS", "fecha", hace(4), "cantidad", 250));
        assertThat(ind(d).get("huevosEnExistencia")).isEqualTo(550);
        assertThat(ind(d).get("huevosEnRetiro")).isEqualTo(200);
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA_HUEVOS", "cantidad", 551)))
                .isEqualTo(HttpStatus.CONFLICT);
        // Una venta con fecha dentro del retiro tampoco.
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA_HUEVOS", "fecha", hace(8), "cantidad", 10)))
                .isEqualTo(HttpStatus.CONFLICT);
        d = post(t, ev, Map.of("tipo", "VENTA_HUEVOS", "cantidad", 500, "datos", Map.of("precioUsd", 60)));
        assertThat(ind(d).get("huevosEnExistencia")).isEqualTo(50);

        // Tratado hoy: retiro vigente, no se vende ni lo que quedaba.
        d = post(t, ev, Map.of("tipo", "VACUNACION", "datos", Map.of("productoId", producto.get("id"))));
        assertThat(lote(d).get("retiroHuevoHasta")).isNotNull();
        assertThat(postFallido(t, ev, Map.of("tipo", "VENTA_HUEVOS", "cantidad", 10)))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(getLista(t, "/api/establecimientos/" + finca + "/lotes").getFirst().get("retiroHuevoHasta"))
                .isNotNull();
        // Una venta de antes del tratamiento sí (cargada tarde, sin señal).
        d = post(t, ev, Map.of("tipo", "VENTA_HUEVOS", "fecha", hace(2), "cantidad", 10));
        assertThat(ind(d).get("huevosEnExistencia")).isEqualTo(40);

        // Un tratamiento viejo cargado tarde se acepta aunque deje una venta pasada
        // sin huevos aptos (solo se valida lo que se registra).
        d = post(t, ev, Map.of("tipo", "TRATAMIENTO", "fecha", hace(16), "datos", Map.of("productoId", producto.get("id"))));
        assertThat(ind(d).get("huevosEnRetiro")).isEqualTo(500);
        assertThat(ind(d).get("huevosEnExistencia")).isEqualTo(0);

        // En un lote de engorde el producto no deja retiro de huevo.
        var e = post(t, "/api/establecimientos/" + finca + "/lotes", Map.of("codigo", "C-1", "especieId", 6,
                "proposito", "ENGORDE", "cantidad", 50, "fechaIngreso", hace(5)));
        e = post(t, "/api/lotes/" + lote(e).get("id") + "/eventos", Map.of("tipo", "TRATAMIENTO",
                "datos", Map.of("productoId", producto.get("id"))));
        assertThat(lote(e).get("retiroHuevoHasta")).isNull();
    }
}
