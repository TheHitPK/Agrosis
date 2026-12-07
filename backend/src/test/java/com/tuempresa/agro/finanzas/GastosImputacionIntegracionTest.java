package com.tuempresa.agro.finanzas;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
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
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;
import com.tuempresa.agro.reportes.Periodo;

/** Pendientes de la 5a: imputar líneas a rodeo/animal/lote/activo, IGTF y factura adjunta. */
@SuppressWarnings("unchecked")
class GastosImputacionIntegracionTest extends IntegracionBase {

    String t;
    String finca;
    String rodeo;
    String vacaA;   // en el rodeo "Ceba"
    String vacaB;   // sin rodeo
    String lote;
    String tractor;

    @BeforeEach
    void preparar() {
        t = tokenNuevoCliente("Hato Imputación");
        finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Imputada")).get("id");
        rodeo = (String) post(t, ruta("/rodeos"), Map.of("nombre", "Ceba", "proposito", "CEBA")).get("id");
        Instant hace90 = Instant.now().minus(90, ChronoUnit.DAYS);
        vacaA = animal(Map.of("identificacion", "A-1", "sexo", "H", "origen", "COMPRA", "rodeoId", rodeo,
                "fechaNacimiento", LocalDate.now(Periodo.ZONA).minusYears(3).toString(),
                "fechaIngreso", hace90.toString(), "pesoKg", 400));
        vacaB = animal(Map.of("identificacion", "B-1", "sexo", "H", "origen", "COMPRA",
                "fechaNacimiento", LocalDate.now(Periodo.ZONA).minusYears(3).toString(),
                "fechaIngreso", hace90.toString(), "pesoKg", 400));
        lote = UUID.randomUUID().toString();
        post(t, ruta("/lotes"), Map.of("id", lote, "codigo", "G1-L1", "especieId", 6, "proposito", "ENGORDE",
                "fechaIngreso", Instant.now().minus(10, ChronoUnit.DAYS).toString(), "cantidad", 500));
        tractor = UUID.randomUUID().toString();
        post(t, ruta("/activos"), Map.of("id", tractor, "nombre", "Tractor 1", "tipo", "TRACTOR"));
    }

    @Test
    void cadaLineaVaASuDestinoYElIgtfSeSumaComoImpuesto() {
        var gasto = post(t, "/api/finanzas/gastos", gasto(true, null, List.of(
                linea("Alimento", "ALIMENTO", 100, null, null),
                linea("Sal mineral", "ALIMENTO", 60, "RODEO", rodeo),
                linea("Consulta", "VETERINARIO", 40, "ANIMAL", vacaB),
                linea("Alimento pollos", "ALIMENTO", 200, "LOTE", lote),
                linea("Repuesto", "MANTENIMIENTO", 80, "ACTIVO", tractor))));

        // 480 de líneas + IGTF 3 % sobre todo = 14,40 → 494,40.
        assertThat(num(gasto, "totalUsd")).isEqualTo(494.4);
        assertThat(num(gasto, "baseIgtf")).isEqualTo(480.0);
        List<Map<String, Object>> items = (List<Map<String, Object>>) gasto.get("items");
        assertThat(items).hasSize(6);
        assertThat(items.get(1)).containsEntry("destino", "RODEO").containsEntry("destinoNombre", "Ceba");
        assertThat(items.get(2)).containsEntry("destino", "ANIMAL").containsEntry("destinoNombre", "B-1");
        assertThat(items.get(4)).containsEntry("destinoNombre", "Tractor 1");
        Map<String, Object> igtf = items.get(5);
        assertThat(igtf).containsEntry("esIgtf", true).containsEntry("categoria", "IMPUESTOS")
                .containsEntry("descripcion", "IGTF 3 %");
        assertThat(igtf.get("destino")).isNull(); // las líneas van a destinos distintos
        assertThat(num(igtf, "monto")).isEqualTo(14.4);

        // Costo por animal: el alimento sin destino, el repuesto del tractor y el IGTF (100 + 80 + 14,40)
        // se reparten 50/50; la sal es toda de A (único del rodeo); la consulta toda de B; lo del lote, de nadie.
        assertThat(num(get(t, "/api/animales/" + vacaA + "/economia"), "gastosFincaUsd")).isEqualTo(157.2);
        assertThat(num(get(t, "/api/animales/" + vacaB + "/economia"), "gastosFincaUsd")).isEqualTo(137.2);
        assertThat(num(get(t, ruta("/economia")), "gastosSinRepartirUsd")).isZero();

        // Lo gastado en el lote y en el tractor aparece en sus fichas.
        Map<String, Object> gl = (Map<String, Object>) get(t, "/api/lotes/" + lote).get("gastos");
        assertThat(num(gl, "totalUsd")).isEqualTo(200.0);
        Map<String, Object> ga = (Map<String, Object>) get(t, "/api/activos/" + tractor).get("gastos");
        assertThat(num(ga, "totalUsd")).isEqualTo(80.0);
        assertThat((List<Map<String, Object>>) ga.get("recientes")).singleElement()
                .satisfies(l -> assertThat(l).containsEntry("descripcion", "Repuesto"));

        // Pago parcial en divisas, todo al tractor: el IGTF (3 % de 50 = 1,50) también va al tractor.
        var otro = post(t, "/api/finanzas/gastos", gasto(true, 50, List.of(
                linea("Cauchos", "MANTENIMIENTO", 100, "ACTIVO", tractor))));
        assertThat(num(otro, "totalUsd")).isEqualTo(101.5);
        ga = (Map<String, Object>) get(t, "/api/activos/" + tractor).get("gastos");
        assertThat(num(ga, "totalUsd")).isEqualTo(181.5);
        assertThat(ga.get("lineas")).isEqualTo(3);

        // Un gasto anulado deja de contar.
        post(t, "/api/finanzas/gastos/" + otro.get("id") + "/anular", Map.of("motivo", "Duplicado"));
        assertThat(num((Map<String, Object>) get(t, "/api/activos/" + tractor).get("gastos"), "totalUsd"))
                .isEqualTo(80.0);
    }

    @Test
    void loDeUnRodeoSeRepartePorDondeEstabaCadaAnimalEseMes() {
        // Mes pasado completo: A estuvo en Ceba todo el mes; B entró el día 11. Hoy A ya está en otro rodeo.
        LocalDate mesPasado = LocalDate.now(Periodo.ZONA).withDayOfMonth(1).minusMonths(1);
        int largo = mesPasado.lengthOfMonth();
        String cria = (String) post(t, ruta("/rodeos"), Map.of("nombre", "Cría", "proposito", "CRIA")).get("id");
        post(t, "/api/animales/" + vacaB + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "CAMBIO_RODEO", "fecha", mediodia(mesPasado.plusDays(10)), "datos", Map.of("rodeoId", rodeo)));
        post(t, "/api/animales/" + vacaA + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "CAMBIO_RODEO", "fecha", Instant.now().toString(), "datos", Map.of("rodeoId", cria)));

        Map<String, Object> g = gasto(false, null, List.of(linea("Sal mineral", "ALIMENTO", 100, "RODEO", rodeo)));
        g.put("fecha", mesPasado.plusDays(20).toString());
        post(t, "/api/finanzas/gastos", g);

        // Días en Ceba ese mes: A = largo, B = largo − 10. Antes iba todo a B (el rodeo actual).
        double total = largo + (largo - 10);
        assertThat(num(get(t, "/api/animales/" + vacaA + "/economia"), "gastosFincaUsd"))
                .isCloseTo(100 * largo / total, org.assertj.core.data.Offset.offset(0.01));
        assertThat(num(get(t, "/api/animales/" + vacaB + "/economia"), "gastosFincaUsd"))
                .isCloseTo(100 * (largo - 10) / total, org.assertj.core.data.Offset.offset(0.01));
        assertThat(num(get(t, ruta("/economia")), "gastosSinRepartirUsd")).isZero();

        // Si se anula el cambio de B, la sal es toda de A.
        Map<String, Object> ficha = get(t, "/api/animales/" + vacaB);
        String cambio = ((List<Map<String, Object>>) ficha.get("eventos")).stream()
                .filter(e -> "CAMBIO_RODEO".equals(e.get("tipo"))).findFirst().orElseThrow().get("id").toString();
        post(t, "/api/animales/" + vacaB + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "ANULACION", "datos", Map.of("eventoId", cambio)));
        assertThat(num(get(t, "/api/animales/" + vacaA + "/economia"), "gastosFincaUsd")).isEqualTo(100.0);
        assertThat(num(get(t, "/api/animales/" + vacaB + "/economia"), "gastosFincaUsd")).isZero();
    }

    private static String mediodia(LocalDate d) {
        return d.atTime(12, 0).atZone(Periodo.ZONA).toInstant().toString();
    }

    @Test
    void costoYResultadoDelLote() {
        post(t, "/api/finanzas/gastos", gasto(false, null, List.of(
                linea("500 pollitos", "COMPRA_ANIMALES", 400, "LOTE", lote),
                linea("Alimento iniciador", "ALIMENTO", 600, "LOTE", lote),
                linea("Vitaminas", "MEDICAMENTOS", 50, "LOTE", lote))));

        // Sin pesada no se valora lo que queda: hay costo pero no resultado.
        Map<String, Object> ec = economiaLote();
        assertThat(num(ec, "compraUsd")).isEqualTo(400.0);
        assertThat(num(ec, "gastosUsd")).isEqualTo(600.0); // los medicamentos no suman
        assertThat(num(ec, "costoTotalUsd")).isEqualTo(1000.0);
        assertThat(num(ec, "costoPorAnimalUsd")).isEqualTo(2.0);
        assertThat(ec.get("valorEnPieUsd")).isNull();
        assertThat(ec.get("resultadoUsd")).isNull();
        assertThat((List<String>) ec.get("avisos"))
                .anySatisfy(a -> assertThat(a).contains("50.00 de medicamentos"))
                .anySatisfy(a -> assertThat(a).contains("pesada"));

        // Pesada (2 kg promedio) y venta de 200 pollos: 420 kg por USD 840 → 2 USD/kg.
        eventoLote(Map.of("tipo", "PESADA", "cantidad", 50, "kg", 2.0));
        eventoLote(Map.of("tipo", "VENTA", "cantidad", 200, "kg", 420, "datos", Map.of("precioUsd", 840)));
        ec = economiaLote();
        assertThat(num(ec, "ventasUsd")).isEqualTo(840.0);
        assertThat(num(ec, "precioKgUsd")).isEqualTo(2.0);
        assertThat(num(ec, "valorEnPieUsd")).isEqualTo(1200.0); // 300 × 2 kg × 2 USD
        assertThat(num(ec, "costoKgUsd")).isEqualTo(0.98);      // 1000 ÷ (420 + 600 kg)
        assertThat(num(ec, "resultadoUsd")).isEqualTo(1040.0);  // 840 + 1200 − 1000
        assertThat((List<Map<String, Object>>) ec.get("gastosPorCategoria")).singleElement()
                .satisfies(r -> assertThat(r).containsEntry("categoria", "ALIMENTO"));

        // Se venden los 300 que quedan sin precio: el lote cierra, lo que queda vale 0 y se avisa.
        eventoLote(Map.of("tipo", "VENTA", "cantidad", 300));
        ec = economiaLote();
        assertThat(num(ec, "valorEnPieUsd")).isZero();
        assertThat(num(ec, "resultadoUsd")).isEqualTo(-160.0);
        assertThat((List<String>) ec.get("avisos")).contains("Una venta no tiene precio");
    }

    @Test
    void ventaDeHuevosEnElLoteYEnFinanzas() {
        String gallinas = UUID.randomUUID().toString();
        post(t, ruta("/lotes"), Map.of("id", gallinas, "codigo", "P-1", "especieId", 5, "proposito", "POSTURA",
                "fechaIngreso", Instant.now().minus(10, ChronoUnit.DAYS).toString(), "cantidad", 100));
        post(t, "/api/finanzas/gastos", gasto(false, null, List.of(
                linea("100 gallinas", "COMPRA_ANIMALES", 300, "LOTE", gallinas),
                linea("Alimento postura", "ALIMENTO", 200, "LOTE", gallinas))));

        eventoLote(gallinas, Map.of("tipo", "PRODUCCION_HUEVOS", "cantidad", 600, "datos", Map.of("rotos", 20)));
        // Hay 580 sanos: no se venden 600.
        assertThat(postFallido(t, "/api/lotes/" + gallinas + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "VENTA_HUEVOS", "cantidad", 600))).isEqualTo(HttpStatus.BAD_REQUEST);
        var ficha = eventoLote(gallinas, Map.of("tipo", "VENTA_HUEVOS", "cantidad", 360,
                "datos", Map.of("precioUsd", 54, "comprador", "Bodega")));
        Map<String, Object> ind = (Map<String, Object>) ficha.get("indicadores");
        assertThat(num(ind, "huevosVendidos")).isEqualTo(360.0);
        assertThat(num(ind, "huevosEnExistencia")).isEqualTo(220.0);
        assertThat(((Map<String, Object>) ficha.get("lote")).get("cantidadActual")).isEqualTo(100); // no saca aves

        // Resultado sin valorar las gallinas (no hay venta de aves): 54 − 500.
        Map<String, Object> ec = (Map<String, Object>) ficha.get("economia");
        assertThat(num(ec, "ventasHuevosUsd")).isEqualTo(54.0);
        assertThat(num(ec, "precioHuevoUsd")).isEqualTo(0.15);
        assertThat(num(ec, "costoPorHuevoUsd")).isEqualTo(0.8333); // 500 ÷ 600 recogidos
        assertThat(num(ec, "resultadoUsd")).isEqualTo(-446.0);
        assertThat((List<String>) ec.get("avisos")).anySatisfy(a -> assertThat(a).contains("aves que quedan"));

        // Un lote de engorde no vende huevos.
        assertThat(postFallido(t, "/api/lotes/" + lote + "/eventos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "VENTA_HUEVOS", "cantidad", 10))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Finanzas ve la venta de huevos y la de animales del lote; el balance las suma.
        eventoLote(lote, Map.of("tipo", "VENTA", "cantidad", 100, "kg", 210, "datos", Map.of("precioUsd", 420)));
        List<Map<String, Object>> ventas = getLista(t, "/api/finanzas/ventas?establecimientoId=" + finca);
        assertThat(ventas).hasSize(2);
        assertThat(ventas).anySatisfy(v -> assertThat(v).containsEntry("tipo", "HUEVOS")
                .containsEntry("identificacion", "P-1").containsEntry("cantidad", 360).containsEntry("loteId", gallinas));
        assertThat(ventas).anySatisfy(v -> assertThat(v).containsEntry("tipo", "LOTE").containsEntry("cantidad", 100));
        var resumen = get(t, "/api/finanzas/resumen?periodo=MES&establecimientoId=" + finca);
        assertThat(num(resumen, "totalVentasUsd")).isEqualTo(474.0);
        List<Map<String, Object>> periodos = (List<Map<String, Object>>) resumen.get("periodos");
        assertThat(periodos.get(periodos.size() - 1).get("cabezasVendidas")).isEqualTo(100); // los huevos no son cabezas
    }

    private Map<String, Object> economiaLote() {
        return (Map<String, Object>) get(t, "/api/lotes/" + lote).get("economia");
    }

    private void eventoLote(Map<String, Object> datos) {
        eventoLote(lote, datos);
    }

    private Map<String, Object> eventoLote(String loteId, Map<String, Object> datos) {
        Map<String, Object> cuerpo = new HashMap<>(datos);
        cuerpo.put("id", UUID.randomUUID().toString());
        return post(t, "/api/lotes/" + loteId + "/eventos", cuerpo);
    }

    @Test
    void validacionesDeImputacionEIgtf() {
        // Más pagado en divisas que el total, o base sin pago en divisas.
        assertThat(postFallido(t, "/api/finanzas/gastos", gasto(true, 150, List.of(linea("X", "OTROS", 100, null, null)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(t, "/api/finanzas/gastos", gasto(false, 50, List.of(linea("X", "OTROS", 100, null, null)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        // Destino sin id.
        assertThat(postFallido(t, "/api/finanzas/gastos", gasto(false, null, List.of(linea("X", "OTROS", 10, "LOTE", null)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        // Destino de otra finca.
        String otraFinca = (String) post(t, "/api/establecimientos", Map.of("nombre", "Otra")).get("id");
        String bomba = UUID.randomUUID().toString();
        post(t, "/api/establecimientos/" + otraFinca + "/activos", Map.of("id", bomba, "nombre", "Bomba", "tipo", "BOMBA"));
        assertThat(postFallido(t, "/api/finanzas/gastos", gasto(false, null, List.of(linea("X", "OTROS", 10, "ACTIVO", bomba)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        // Gasto general (sin finca) imputado a algo.
        Map<String, Object> general = gasto(false, null, List.of(linea("X", "OTROS", 10, "ACTIVO", tractor)));
        general.remove("establecimientoId");
        assertThat(postFallido(t, "/api/finanzas/gastos", general)).isEqualTo(HttpStatus.BAD_REQUEST);
        // Destino de otra cuenta: no existe para este cliente.
        String ajeno = tokenNuevoCliente("Vecino");
        String fincaAjena = (String) post(ajeno, "/api/establecimientos", Map.of("nombre", "Ajena")).get("id");
        String suyo = UUID.randomUUID().toString();
        post(ajeno, "/api/establecimientos/" + fincaAjena + "/activos", Map.of("id", suyo, "nombre", "T", "tipo", "TRACTOR"));
        assertThat(postFallido(t, "/api/finanzas/gastos", gasto(false, null, List.of(linea("X", "OTROS", 10, "ACTIVO", suyo)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void facturaEnFotoOPdfSoloParaGestion() throws IOException {
        String id = (String) post(t, "/api/finanzas/gastos",
                gasto(false, null, List.of(linea("Gasoil", "COMBUSTIBLE", 50, "ACTIVO", tractor)))).get("id");

        var conFoto = subir(t, id, jpeg(), "factura.jpg");
        assertThat(conFoto.get("facturaTipo")).isEqualTo("image/jpeg");
        String foto = (String) conFoto.get("facturaId");

        byte[] pdf = "%PDF-1.4\n1 0 obj <<>> endobj\ntrailer <<>>\n%%EOF".getBytes(StandardCharsets.US_ASCII);
        var conPdf = subir(t, id, pdf, "factura.pdf");
        assertThat(conPdf.get("facturaTipo")).isEqualTo("application/pdf");
        assertThat(conPdf.get("facturaId")).isNotEqualTo(foto);
        // El listado también trae el tipo.
        assertThat(getLista(t, "/api/finanzas/gastos?establecimientoId=" + finca)).singleElement()
                .satisfies(g -> assertThat(g).containsEntry("facturaTipo", "application/pdf"));

        var bajada = http.get().uri("/api/archivos/" + conPdf.get("facturaId")).header("Authorization", "Bearer " + t)
                .retrieve().toEntity(byte[].class);
        assertThat(bajada.getHeaders().getContentType()).isEqualTo(MediaType.APPLICATION_PDF);
        assertThat(bajada.getBody()).isEqualTo(pdf);

        // Un texto cualquiera no se acepta.
        assertThat(estado(() -> subir(t, id, "hola".getBytes(StandardCharsets.UTF_8), "x.txt")))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // Un operador de la finca no sube ni ve facturas.
        String email = "op+" + UUID.randomUUID() + "@x.ve";
        var invitado = post(t, "/api/usuarios", Map.of("nombre", "Operador", "email", email, "rol", "OPERADOR",
                "establecimientoIds", List.of(finca)));
        String op = (String) http.post().uri("/api/auth/login")
                .body(Map.of("email", email, "password", invitado.get("claveTemporal"))).retrieve().body(MAPA).get("token");
        assertThat(estado(() -> subir(op, id, pdf, "f.pdf"))).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(estado(() -> http.get().uri("/api/archivos/" + conPdf.get("facturaId"))
                .header("Authorization", "Bearer " + op).retrieve().toEntity(byte[].class)))
                .isEqualTo(HttpStatus.NOT_FOUND);
        // Y el operador tampoco ve los montos del tractor ni del lote.
        assertThat(get(op, "/api/activos/" + tractor).get("gastos")).isNull();
        assertThat(get(op, "/api/lotes/" + lote).get("gastos")).isNull();
        assertThat(get(op, "/api/lotes/" + lote).get("economia")).isNull();

        // Anulado: ya no se le adjunta nada.
        post(t, "/api/finanzas/gastos/" + id + "/anular", Map.of("motivo", "Error"));
        assertThat(estado(() -> subir(t, id, pdf, "f.pdf"))).isEqualTo(HttpStatus.CONFLICT);
    }

    // ---------------------------------------------------------------- helpers

    private String ruta(String s) {
        return "/api/establecimientos/" + finca + s;
    }

    private String animal(Map<String, Object> datos) {
        return (String) ((Map<?, ?>) post(t, ruta("/animales"), new HashMap<>(datos)).get("animal")).get("id");
    }

    private Map<String, Object> gasto(boolean divisas, Number baseIgtf, List<Map<String, Object>> items) {
        Map<String, Object> g = new HashMap<>(Map.of("fecha", LocalDate.now(Periodo.ZONA).toString(),
                "establecimientoId", finca, "moneda", "USD", "items", items, "pagoDivisas", divisas));
        if (baseIgtf != null) {
            g.put("baseIgtf", baseIgtf);
        }
        return g;
    }

    private static Map<String, Object> linea(String desc, String cat, Number precio, String destino, String destinoId) {
        Map<String, Object> l = new HashMap<>(Map.of("descripcion", desc, "categoria", cat, "cantidad", 1,
                "precioUnitario", precio));
        if (destino != null) {
            l.put("destino", destino);
        }
        if (destinoId != null) {
            l.put("destinoId", destinoId);
        }
        return l;
    }

    private Map<String, Object> subir(String tk, String gastoId, byte[] bytes, String nombre) {
        LinkedMultiValueMap<String, Object> form = new LinkedMultiValueMap<>();
        form.add("archivo", new ByteArrayResource(bytes) {
            @Override
            public String getFilename() {
                return nombre;
            }
        });
        return http.post().uri("/api/finanzas/gastos/" + gastoId + "/factura").header("Authorization", "Bearer " + tk)
                .contentType(MediaType.MULTIPART_FORM_DATA).body(form).retrieve().body(MAPA);
    }

    private static HttpStatusCode estado(Runnable r) {
        try {
            r.run();
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error HTTP");
    }

    private static byte[] jpeg() throws IOException {
        var img = new java.awt.image.BufferedImage(800, 600, java.awt.image.BufferedImage.TYPE_INT_RGB);
        var out = new java.io.ByteArrayOutputStream();
        javax.imageio.ImageIO.write(img, "jpg", out);
        return out.toByteArray();
    }

    private static double num(Map<?, ?> m, String k) {
        return ((Number) m.get(k)).doubleValue();
    }
}
