package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;

import com.tuempresa.agro.IntegracionBase;

/** Índices de pesaje por periodo (time_bucket) y comparación con el periodo anterior. */
class IndicadoresPesoTest extends IntegracionBase {

    private static final ZoneId CARACAS = ZoneId.of("America/Caracas");

    @Test
    void indicesMensualesConGdpYVariacionContraElMesAnterior() {
        String token = tokenNuevoCliente("Hato Índices");
        String finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Índices")).get("id");

        // Día 15 a mediodía de los últimos 3 meses: lejos de los bordes del bucket.
        LocalDate mesActual = LocalDate.now(CARACAS).withDayOfMonth(1);
        LocalDate d0 = mesActual.minusMonths(3).withDayOfMonth(15);
        LocalDate d1 = mesActual.minusMonths(2).withDayOfMonth(15);
        LocalDate d2 = mesActual.minusMonths(1).withDayOfMonth(15);

        Map<String, Object> vaca = post(token, "/api/establecimientos/" + finca + "/animales", Map.of(
                "identificacion", "I-1", "sexo", "H", "origen", "COMPRA",
                "fechaIngreso", instante(d0), "pesoKg", 400));
        String id = (String) ((Map<?, ?>) vaca.get("animal")).get("id");
        post(token, "/api/animales/" + id + "/eventos", Map.of("tipo", "PESADA", "fecha", instante(d1), "pesoKg", 430));
        post(token, "/api/animales/" + id + "/eventos", Map.of("tipo", "PESADA", "fecha", instante(d2), "pesoKg", 445));

        // Una pesada errónea en el mes pasado, anulada: no debe contar.
        Map<String, Object> erronea = post(token, "/api/animales/" + id + "/eventos",
                Map.of("tipo", "PESADA", "fecha", instante(d2.plusDays(2)), "pesoKg", 900));
        String erroneaId = (String) eventos(erronea).getFirst().get("id");
        post(token, "/api/animales/" + id + "/eventos", Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", erroneaId)));

        Map<String, Object> ind = get(token, "/api/establecimientos/" + finca + "/indicadores/peso?periodo=MES");
        List<Map<String, Object>> periodos = periodos(ind);
        assertThat(periodos).hasSize(12);
        assertThat(periodos.getLast().get("inicio")).isEqualTo(mesActual.toString());

        Map<String, Object> mes0 = periodo(periodos, d0.withDayOfMonth(1));
        Map<String, Object> mes1 = periodo(periodos, d1.withDayOfMonth(1));
        Map<String, Object> mes2 = periodo(periodos, d2.withDayOfMonth(1));

        double gdp1 = 30.0 / ChronoUnit.DAYS.between(d0, d1);
        double gdp2 = 15.0 / ChronoUnit.DAYS.between(d1, d2);

        // Mes de ingreso: hay peso pero no GDP (no hay pesaje previo).
        assertThat(mes0.get("pesajes")).isEqualTo(1);
        assertThat(mes0.get("gdpPromedioKgDia")).isNull();

        assertThat(num(mes1, "gdpPromedioKgDia")).isCloseTo(gdp1, within(0.001));
        assertThat(num(mes2, "pesajes")).isEqualTo(1.0);                       // la anulada no cuenta
        assertThat(num(mes2, "pesoPromedioKg")).isEqualTo(445.0);
        assertThat(num(mes2, "gdpPromedioKgDia")).isCloseTo(gdp2, within(0.001));
        assertThat(num(mes2, "variacionGdpKgDia")).isCloseTo(gdp2 - gdp1, within(0.002));
        assertThat(num(mes2, "variacionPesoPct")).isCloseTo(3.5, within(0.05));  // 430 -> 445

        // Vista semanal y anual también responden con series continuas.
        assertThat(periodos(get(token, "/api/establecimientos/" + finca + "/indicadores/peso?periodo=SEMANA"))).hasSize(12);
        assertThat(periodos(get(token, "/api/establecimientos/" + finca + "/indicadores/peso?periodo=ANIO"))).hasSize(5);

        // Otro cliente no ve nada de esta finca.
        String ajeno = tokenNuevoCliente("Otro");
        assertThat(codigoGet(ajeno, "/api/establecimientos/" + finca + "/indicadores/peso")).isEqualTo(404);
    }

    @Test
    void elPesoAlNacerNoEntraEnElPromedioYSePuedeFiltrarPorCategoria() {
        String token = tokenNuevoCliente("Hato Categorías");
        String finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Categorías")).get("id");
        String ruta = "/api/establecimientos/" + finca;

        LocalDate mesActual = LocalDate.now(CARACAS).withDayOfMonth(1);
        LocalDate d1 = mesActual.minusMonths(2).withDayOfMonth(15);
        LocalDate d2 = mesActual.minusMonths(1).withDayOfMonth(15);

        // Novilla (hembra sin fecha de nacimiento ni partos) pesada en ambos meses.
        Map<String, Object> novilla = post(token, ruta + "/animales", Map.of(
                "identificacion", "N-1", "sexo", "H", "origen", "COMPRA", "fechaIngreso", instante(d1), "pesoKg", 430));
        post(token, "/api/animales/" + idDe(novilla) + "/eventos",
                Map.of("tipo", "PESADA", "fecha", instante(d2), "pesoKg", 445));

        // Becerro nacido el día d1 con 30 kg y pesado en d2 con 60 kg.
        Map<String, Object> becerro = post(token, ruta + "/animales", Map.of(
                "identificacion", "B-1", "sexo", "M", "origen", "NACIMIENTO",
                "fechaNacimiento", d1.toString(), "pesoKg", 30));
        post(token, "/api/animales/" + idDe(becerro) + "/eventos",
                Map.of("tipo", "PESADA", "fecha", instante(d2), "pesoKg", 60));

        // Todos: en el mes del nacimiento, el peso al nacer no baja el promedio.
        List<Map<String, Object>> todos = periodos(get(token, ruta + "/indicadores/peso?periodo=MES"));
        Map<String, Object> mes1 = periodo(todos, d1.withDayOfMonth(1));
        assertThat(num(mes1, "pesoPromedioKg")).isEqualTo(430.0);
        assertThat(num(mes1, "pesajes")).isEqualTo(1.0);
        // En d2 cuentan ambos; la GDP del becerro parte del peso al nacer.
        Map<String, Object> mes2 = periodo(todos, d2.withDayOfMonth(1));
        assertThat(num(mes2, "pesajes")).isEqualTo(2.0);

        // Solo novillas.
        Map<String, Object> soloNovillas = periodo(
                periodos(get(token, ruta + "/indicadores/peso?periodo=MES&categoria=NOVILLA")), d2.withDayOfMonth(1));
        assertThat(num(soloNovillas, "pesoPromedioKg")).isEqualTo(445.0);

        // Solo becerros: GDP desde el nacimiento (medianoche de d1) hasta d2 a mediodía.
        Map<String, Object> soloBecerros = periodo(
                periodos(get(token, ruta + "/indicadores/peso?periodo=MES&categoria=BECERRO")), d2.withDayOfMonth(1));
        double dias = ChronoUnit.HOURS.between(d1.atStartOfDay(), d2.atTime(LocalTime.NOON)) / 24.0;
        assertThat(num(soloBecerros, "pesoPromedioKg")).isEqualTo(60.0);
        assertThat(num(soloBecerros, "gdpPromedioKgDia")).isCloseTo(30.0 / dias, within(0.001));

        // Una categoría sin animales devuelve la serie vacía, no un error.
        assertThat(periodos(get(token, ruta + "/indicadores/peso?periodo=MES&categoria=TORO")))
                .hasSize(12).allSatisfy(p -> assertThat(p.get("pesajes")).isEqualTo(0));
    }

    private static String idDe(Map<String, Object> detalle) {
        return (String) ((Map<?, ?>) detalle.get("animal")).get("id");
    }

    private int codigoGet(String token, String uri) {
        try {
            get(token, uri);
            return 200;
        } catch (org.springframework.web.client.HttpClientErrorException e) {
            return e.getStatusCode().value();
        }
    }

    private static String instante(LocalDate d) {
        return d.atTime(LocalTime.NOON).atZone(CARACAS).toInstant().toString();
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> periodos(Map<String, Object> ind) {
        return (List<Map<String, Object>>) ind.get("periodos");
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> eventos(Map<String, Object> detalle) {
        return (List<Map<String, Object>>) detalle.get("eventos");
    }

    private static Map<String, Object> periodo(List<Map<String, Object>> periodos, LocalDate inicio) {
        return periodos.stream().filter(p -> inicio.toString().equals(p.get("inicio"))).findFirst().orElseThrow();
    }

    private static double num(Map<String, Object> m, String clave) {
        return ((Number) m.get(clave)).doubleValue();
    }
}
