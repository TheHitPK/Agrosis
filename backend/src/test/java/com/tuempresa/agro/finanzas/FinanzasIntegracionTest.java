package com.tuempresa.agro.finanzas;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.BadSqlGrammarException;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

/** Fase 5a: gastos con líneas, USD/VES, anulación, ventas y balance. */
class FinanzasIntegracionTest extends IntegracionBase {

    private static final ZoneId CARACAS = ZoneId.of("America/Caracas");

    String token;
    String finca;
    String proveedor;

    @BeforeEach
    void preparar() {
        token = tokenNuevoCliente("Hato Finanzas");
        finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Finanzas")).get("id");
        proveedor = (String) post(token, "/api/contactos", Map.of(
                "tipo", "PROVEEDOR", "nombre", "Agropecuaria El Llano", "rif", "j123456789")).get("id");
    }

    @Test
    void gastoEnDolaresConVariasLineasEIva() {
        Map<String, Object> g = post(token, "/api/finanzas/gastos", Map.of(
                "fecha", hoy().toString(), "establecimientoId", finca, "contactoId", proveedor,
                "numeroDocumento", "A-0001", "moneda", "USD",
                "items", List.of(
                        Map.of("descripcion", "Alimento concentrado 40 kg", "categoria", "ALIMENTO",
                                "cantidad", 10, "precioUnitario", 25),
                        Map.of("descripcion", "Ivermectina 1% 500 ml", "categoria", "MEDICAMENTOS",
                                "cantidad", 2, "precioUnitario", 15, "alicuotaIva", 16))));

        assertThat(num(g, "total")).isEqualTo(284.80);       // 250 + 2×15×1,16
        assertThat(num(g, "totalUsd")).isEqualTo(284.80);
        assertThat(((Map<?, ?>) g.get("proveedor")).get("rif")).isEqualTo("J-12345678-9");
        assertThat(g.get("establecimientoNombre")).isEqualTo("Hato Finanzas");
        assertThat((List<?>) g.get("items")).hasSize(2);
    }

    @Test
    void gastoEnBolivaresSeConvierteConLaTasaBcv() {
        Map<String, Object> g = post(token, "/api/finanzas/gastos", Map.of(
                "fecha", hoy().toString(), "moneda", "VES", "tasaBcv", 40,
                "items", List.of(Map.of("descripcion", "Consulta veterinaria", "categoria", "VETERINARIO",
                        "cantidad", 1, "precioUnitario", 4000, "alicuotaIva", 16))));
        assertThat(num(g, "total")).isEqualTo(4640.0);
        assertThat(num(g, "totalUsd")).isEqualTo(116.0);
        assertThat(g.get("establecimientoId")).isNull();      // gasto general

        assertThat(num(get(token, "/api/finanzas/tasa-reciente"), "tasaBcv")).isEqualTo(40.0);

        // Sin tasa en VES, o con una alícuota inexistente: 400.
        assertThat(postFallido(token, "/api/finanzas/gastos", Map.of("fecha", hoy().toString(), "moneda", "VES",
                "items", List.of(Map.of("descripcion", "x", "categoria", "OTROS", "cantidad", 1, "precioUnitario", 1)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(token, "/api/finanzas/gastos", Map.of("fecha", hoy().toString(), "moneda", "USD",
                "items", List.of(Map.of("descripcion", "x", "categoria", "OTROS", "cantidad", 1, "precioUnitario", 1,
                        "alicuotaIva", 12)))))
                .isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void laMismaFacturaDelMismoProveedorNoSeCargaDosVeces() {
        Map<String, Object> gasto = Map.of("fecha", hoy().toString(), "contactoId", proveedor,
                "numeroDocumento", "B-77", "moneda", "USD",
                "items", List.of(Map.of("descripcion", "Sal mineral", "categoria", "ALIMENTO", "cantidad", 5,
                        "precioUnitario", 12)));
        String id = (String) post(token, "/api/finanzas/gastos", gasto).get("id");
        assertThat(postFallido(token, "/api/finanzas/gastos", gasto)).isEqualTo(HttpStatus.CONFLICT);

        // Anulada, ya se puede volver a cargar (corrección).
        Map<String, Object> anulado = post(token, "/api/finanzas/gastos/" + id + "/anular",
                Map.of("motivo", "precio mal cargado"));
        assertThat(anulado.get("estado")).isEqualTo("ANULADO");
        post(token, "/api/finanzas/gastos", gasto);
    }

    @Test
    void resumenConGastosVentasYBalanceSinLosAnulados() {
        // Gasto vigente de 300 y uno anulado de 1000.
        post(token, "/api/finanzas/gastos", Map.of("fecha", hoy().toString(), "establecimientoId", finca,
                "moneda", "USD", "items", List.of(Map.of("descripcion", "Antiparasitario", "categoria", "MEDICAMENTOS",
                        "cantidad", 1, "precioUnitario", 300))));
        String anulado = (String) post(token, "/api/finanzas/gastos", Map.of("fecha", hoy().toString(),
                "establecimientoId", finca, "moneda", "USD", "items", List.of(Map.of("descripcion", "Error",
                        "categoria", "OTROS", "cantidad", 1, "precioUnitario", 1000)))).get("id");
        post(token, "/api/finanzas/gastos/" + anulado + "/anular", Map.of("motivo", "duplicado"));

        // Venta de un toro por 1200 USD con 500 kg.
        Map<String, Object> toro = post(token, "/api/establecimientos/" + finca + "/animales",
                Map.of("identificacion", "T-1", "sexo", "M", "origen", "COMPRA"));
        String toroId = (String) ((Map<?, ?>) toro.get("animal")).get("id");
        post(token, "/api/animales/" + toroId + "/eventos", Map.of("tipo", "VENTA", "pesoKg", 500,
                "datos", Map.of("precioUsd", 1200, "comprador", "Frigorífico X", "guiaMovilizacion", "SIG-123")));

        Map<String, Object> r = get(token, "/api/finanzas/resumen?periodo=MES&establecimientoId=" + finca);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> periodos = (List<Map<String, Object>>) r.get("periodos");
        Map<String, Object> mes = periodos.getLast();
        assertThat(num(mes, "gastosUsd")).isEqualTo(300.0);
        assertThat(num(mes, "ventasUsd")).isEqualTo(1200.0);
        assertThat(num(mes, "balanceUsd")).isEqualTo(900.0);
        assertThat(num(mes, "cabezasVendidas")).isEqualTo(1.0);
        assertThat(num(mes, "kgVendidos")).isEqualTo(500.0);
        assertThat(((Map<?, ?>) mes.get("gastosPorCategoria")).keySet()).extracting(Object::toString)
                .containsExactly("MEDICAMENTOS");
        assertThat(num(r, "balanceUsd")).isEqualTo(900.0);

        List<Map<String, Object>> ventas = getLista(token, "/api/finanzas/ventas?establecimientoId=" + finca);
        assertThat(ventas).singleElement().satisfies(v -> {
            assertThat(v.get("identificacion")).isEqualTo("T-1");
            assertThat(v.get("comprador")).isEqualTo("Frigorífico X");
            assertThat(v.get("guiaMovilizacion")).isEqualTo("SIG-123");
        });
    }

    @Test
    void otroClienteNoVeLosGastosYLaBaseNoPermiteBorrarlos() {
        String id = (String) post(token, "/api/finanzas/gastos", Map.of("fecha", hoy().toString(), "moneda", "USD",
                "items", List.of(Map.of("descripcion", "Gasoil", "categoria", "COMBUSTIBLE", "cantidad", 100,
                        "precioUnitario", 0.5)))).get("id");

        String ajeno = tokenNuevoCliente("Vecino");
        assertThat(getLista(ajeno, "/api/finanzas/gastos")).isEmpty();
        assertThatThrownBy(() -> get(ajeno, "/api/finanzas/gastos/" + id))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND));

        assertThatThrownBy(() -> jdbcApp.update("DELETE FROM comprobante"))
                .isInstanceOf(BadSqlGrammarException.class)
                .rootCause().hasMessageContaining("permission denied for table comprobante");
        assertThatThrownBy(() -> jdbcApp.update("UPDATE item_comprobante SET monto = 0"))
                .isInstanceOf(BadSqlGrammarException.class)
                .rootCause().hasMessageContaining("permission denied for table item_comprobante");
    }

    private static LocalDate hoy() {
        return LocalDate.now(CARACAS);
    }

    private static double num(Map<String, Object> m, String clave) {
        return ((Number) m.get(clave)).doubleValue();
    }
}
