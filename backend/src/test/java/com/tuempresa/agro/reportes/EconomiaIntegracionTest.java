package com.tuempresa.agro.reportes;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

/** Costo y ganancia por animal. */
@SuppressWarnings("unchecked")
class EconomiaIntegracionTest extends IntegracionBase {

    String token;
    String finca;

    @BeforeEach
    void preparar() {
        token = tokenNuevoCliente("Hato Economía");
        finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Economía")).get("id");
    }

    @Test
    void costoCompraMasSanidadMasGastosRepartidosContraValorEstimadoYVenta() {
        Instant hace90 = Instant.now().minus(90, ChronoUnit.DAYS);
        String toro = animal(Map.of("identificacion", "N-1", "sexo", "M", "origen", "COMPRA",
                "fechaNacimiento", LocalDate.now(Periodo.ZONA).minusYears(2).toString(),
                "fechaIngreso", hace90.toString(), "pesoKg", 400, "costoInicialUsd", 600));
        String vaca = animal(Map.of("identificacion", "V-1", "sexo", "H", "origen", "INVENTARIO_INICIAL",
                "partosPrevios", 1, "fechaNacimiento", LocalDate.now(Periodo.ZONA).minusYears(4).toString(),
                "fechaIngreso", hace90.toString(), "pesoKg", 450));

        // Ivermectina a 0,5 USD/ml, 10 ml solo al novillo: 5 USD de sanidad.
        String iver = (String) post(token, "/api/sanidad/productos", Map.of("nombre", "Ivermectina", "tipo",
                "ANTIPARASITARIO", "costoUnidadUsd", 0.5)).get("id");
        post(token, ruta("/sanidad/aplicaciones"), Map.of("tipo", "DESPARASITACION", "productoId", iver,
                "dosis", 10, "animalIds", List.of(toro)));

        // Este mes: 100 de alimento se reparten (50 y 50: los dos estuvieron todo el mes).
        // Medicamentos y compra de animales NO se reparten (ya están en sanidad y en el costo inicial).
        post(token, "/api/finanzas/gastos", Map.of("fecha", LocalDate.now(Periodo.ZONA).toString(),
                "establecimientoId", finca, "moneda", "USD", "items", List.of(
                        Map.of("descripcion", "Alimento", "categoria", "ALIMENTO", "cantidad", 1, "precioUnitario", 100),
                        Map.of("descripcion", "Ivermectina", "categoria", "MEDICAMENTOS", "cantidad", 1,
                                "precioUnitario", 40),
                        Map.of("descripcion", "Novillo", "categoria", "COMPRA_ANIMALES", "cantidad", 1,
                                "precioUnitario", 600))));
        // Un gasto de cuando no había animales: queda sin repartir.
        post(token, "/api/finanzas/gastos", Map.of("fecha", LocalDate.now(Periodo.ZONA).minusDays(400).toString(),
                "establecimientoId", finca, "moneda", "USD", "items", List.of(
                        Map.of("descripcion", "Cerca", "categoria", "MANTENIMIENTO", "cantidad", 1, "precioUnitario", 30))));

        // Precio del kilo: 2,00 general y 1,50 para vacas.
        List<Map<String, Object>> precios = putLista("/api/precios-referencia", Map.of("precios", List.of(
                Map.of("categoria", "GENERAL", "usdKg", 2), Map.of("categoria", "VACA", "usdKg", 1.5))));
        assertThat(precios).filteredOn(p -> "VACA".equals(p.get("categoria")))
                .singleElement().satisfies(p -> assertThat(num(p, "usdKg")).isEqualTo(1.5));

        Map<String, Object> n = get(token, "/api/animales/" + toro + "/economia");
        assertThat(num(n, "costoInicialUsd")).isEqualTo(600.0);
        assertThat(num(n, "sanidadUsd")).isEqualTo(5.0);
        assertThat(num(n, "gastosFincaUsd")).isEqualTo(50.0);
        assertThat(num(n, "costoTotalUsd")).isEqualTo(655.0);
        assertThat(num(n, "precioKgUsd")).isEqualTo(2.0);
        assertThat(num(n, "valorUsd")).isEqualTo(800.0);       // 400 kg × 2
        assertThat(num(n, "gananciaUsd")).isEqualTo(145.0);
        assertThat(n.get("origenValor")).isEqualTo("ESTIMADO");
        assertThat((List<?>) n.get("gastosPorCategoria")).singleElement()
                .satisfies(r -> assertThat(((Map<?, ?>) r).get("categoria")).isEqualTo("ALIMENTO"));

        Map<String, Object> v = get(token, "/api/animales/" + vaca + "/economia");
        assertThat(num(v, "valorUsd")).isEqualTo(675.0);       // 450 kg × 1,5 (precio de vaca)
        assertThat(num(v, "gananciaUsd")).isEqualTo(625.0);    // sin valor de inventario: solo 50 de gastos
        assertThat((List<Object>) v.get("avisos")).containsExactly("Falta el valor de inventario");

        // Se carga el valor de inventario y se vende: ganancia real.
        Map<String, Object> conValor = put("/api/animales/" + vaca + "/costo-inicial", Map.of("costoUsd", 300));
        assertThat(num(conValor, "costoTotalUsd")).isEqualTo(350.0);
        post(token, "/api/animales/" + vaca + "/eventos", Map.of("tipo", "VENTA", "datos", Map.of("precioUsd", 700)));

        Map<String, Object> hato = get(token, ruta("/economia"));
        Map<?, ?> activos = (Map<?, ?>) hato.get("activos");
        Map<?, ?> cerrados = (Map<?, ?>) hato.get("cerrados");
        assertThat(activos.get("animales")).isEqualTo(1);
        assertThat(((Number) activos.get("gananciaUsd")).doubleValue()).isEqualTo(145.0);
        assertThat(cerrados.get("animales")).isEqualTo(1);
        assertThat(((Number) cerrados.get("valorUsd")).doubleValue()).isEqualTo(700.0);
        assertThat(((Number) cerrados.get("gananciaUsd")).doubleValue()).isEqualTo(350.0);
        assertThat(num(hato, "gastosSinRepartirUsd")).isEqualTo(30.0);
    }

    @Test
    void sinPesoNiPrecioLoAvisaYUnNacidoNoTienePrecioDeCompra() {
        String becerro = animal(Map.of("identificacion", "B-1", "sexo", "M", "origen", "NACIMIENTO",
                "fechaNacimiento", LocalDate.now(Periodo.ZONA).minusDays(20).toString()));
        Map<String, Object> e = get(token, "/api/animales/" + becerro + "/economia");
        assertThat(e.get("origenValor")).isEqualTo("SIN_DATOS");
        assertThat(e.get("valorUsd")).isNull();
        assertThat((List<Object>) e.get("avisos")).containsExactly("Falta un pesaje", "Falta el precio del kilo para Becerro");

        assertThatEstado(() -> put("/api/animales/" + becerro + "/costo-inicial", Map.of("costoUsd", 100)),
                HttpStatus.BAD_REQUEST);
        // Otra cuenta no ve la economía de este animal.
        String ajeno = tokenNuevoCliente("Vecino");
        assertThatEstado(() -> get(ajeno, "/api/animales/" + becerro + "/economia"), HttpStatus.NOT_FOUND);
    }

    @Test
    void repartoPorDiasEnLaFinca() {
        LocalDate ini = LocalDate.of(2026, 3, 1);
        LocalDate fin = LocalDate.of(2026, 4, 1);
        assertThat(EconomiaAnimalService.solape(LocalDate.of(2026, 1, 1), fin, ini, fin)).isEqualTo(31);
        assertThat(EconomiaAnimalService.solape(LocalDate.of(2026, 3, 22), fin, ini, fin)).isEqualTo(10);
        assertThat(EconomiaAnimalService.solape(LocalDate.of(2026, 1, 1), LocalDate.of(2026, 3, 2), ini, fin))
                .isEqualTo(1);
        assertThat(EconomiaAnimalService.solape(LocalDate.of(2026, 5, 1), LocalDate.of(2026, 6, 1), ini, fin))
                .isZero();
    }

    // ---------------------------------------------------------------- helpers

    private String ruta(String s) {
        return "/api/establecimientos/" + finca + s;
    }

    private String animal(Map<String, Object> datos) {
        return (String) ((Map<?, ?>) post(token, ruta("/animales"), new HashMap<>(datos)).get("animal")).get("id");
    }

    private Map<String, Object> put(String uri, Object body) {
        return http.put().uri(uri).header("Authorization", "Bearer " + token).body(body).retrieve().body(MAPA);
    }

    private List<Map<String, Object>> putLista(String uri, Object body) {
        return http.put().uri(uri).header("Authorization", "Bearer " + token).body(body).retrieve().body(LISTA);
    }

    private static double num(Map<?, ?> m, String k) {
        return ((Number) m.get(k)).doubleValue();
    }

    private static void assertThatEstado(Runnable r, HttpStatus esperado) {
        try {
            r.run();
        } catch (HttpClientErrorException e) {
            assertThat(e.getStatusCode()).isEqualTo(esperado);
            return;
        }
        throw new AssertionError("Se esperaba " + esperado);
    }
}
