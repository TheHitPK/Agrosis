package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.BadSqlGrammarException;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

/** Fase 2: animales bovinos, eventos inmutables y estado derivado. */
class ProduccionIntegracionTest extends IntegracionBase {

    String token;
    String establecimientoId;

    @BeforeEach
    void finca() {
        token = tokenNuevoCliente("Hato Prueba");
        establecimientoId = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Prueba")).get("id");
    }

    @Test
    void altaDeAnimalCreaEventoDeIngresoYProyectaPeso() {
        Map<String, Object> rodeo = post(token, rutaFinca("/rodeos"), Map.of("nombre", "Vacas de cría", "proposito", "CRIA"));

        Map<String, Object> det = crearVaca("v-101", rodeo.get("id"));

        Map<String, Object> animal = animal(det);
        assertThat(animal.get("identificacion")).isEqualTo("V-101");      // normalizada
        assertThat(animal.get("categoria")).isEqualTo("NOVILLA");          // 3 años, sin partos
        assertThat(animal.get("pesoActualKg")).isEqualTo(420.0);
        assertThat(((Map<?, ?>) animal.get("rodeo")).get("nombre")).isEqualTo("Vacas de cría");
        assertThat(eventos(det)).extracting(e -> e.get("tipo")).containsExactly("INGRESO");
        assertThat(det.get("qrToken")).isNotNull();
    }

    @Test
    @SuppressWarnings("unchecked")
    void elHatoSeListaPorPaginasConBusquedaYCategoria() {
        for (int i = 1; i <= 5; i++) {
            crearVaca("N-" + i, null); // novillas (3 años sin partos)
        }
        post(token, rutaFinca("/animales"), Map.of("identificacion", "V-1", "nombre", "Lucera", "sexo", "H",
                "origen", "INVENTARIO_INICIAL", "partosPrevios", 2));

        Map<String, Object> p = get(token, rutaFinca("/animales/pagina?desde=0&tamano=4"));
        assertThat((List<Map<String, Object>>) p.get("animales")).extracting(a -> a.get("identificacion"))
                .containsExactly("N-1", "N-2", "N-3", "N-4");
        assertThat(p).containsEntry("total", 6).containsEntry("activos", 6).containsEntry("desde", 0);
        assertThat((Map<String, Object>) p.get("porCategoria")).containsEntry("Novilla", 5).containsEntry("Vaca", 1);

        p = get(token, rutaFinca("/animales/pagina?desde=4&tamano=4"));
        assertThat((List<?>) p.get("animales")).hasSize(2);

        // La categoría y la búsqueda filtran en el servidor; los totales siguen siendo de la finca.
        p = get(token, rutaFinca("/animales/pagina?categoria=Vaca"));
        assertThat(p).containsEntry("total", 1).containsEntry("activos", 6);
        p = get(token, rutaFinca("/animales/pagina?q=lucer"));
        assertThat((List<Map<String, Object>>) p.get("animales")).singleElement()
                .satisfies(a -> assertThat(a).containsEntry("identificacion", "V-1"));
        assertThat(get(token, rutaFinca("/animales/pagina?q=n-&categoria=VACA"))).containsEntry("total", 0);
    }

    @Test
    void cicloReproductivoCompletoConPartoYCria() {
        String id = idAnimal(crearVaca("V-200", null));

        evento(id, Map.of("tipo", "SERVICIO", "fecha", haceDias(300), "datos", Map.of("tipoServicio", "IA")));
        Map<String, Object> det = evento(id, Map.of("tipo", "DIAGNOSTICO_PRENEZ", "fecha", haceDias(240),
                "datos", Map.of("resultado", "PRENADA")));
        assertThat(animal(det).get("estadoReproductivo")).isEqualTo("PRENADA");

        det = evento(id, Map.of("tipo", "PARTO", "fecha", haceDias(10),
                "cria", Map.of("identificacion", "B-1", "sexo", "M", "pesoKg", 32)));
        assertThat(animal(det).get("categoria")).isEqualTo("VACA");
        assertThat(animal(det).get("estadoReproductivo")).isEqualTo("VACIA");
        assertThat(det.get("numeroPartos")).isEqualTo(1);
        assertThat((List<?>) det.get("crias")).hasSize(1);

        String criaId = (String) ((Map<?, ?>) ((List<?>) det.get("crias")).getFirst()).get("id");
        Map<String, Object> cria = get(token, "/api/animales/" + criaId);
        assertThat(animal(cria).get("categoria")).isEqualTo("BECERRO");
        assertThat(animal(cria).get("pesoActualKg")).isEqualTo(32.0);
        assertThat(((Map<?, ?>) cria.get("madre")).get("identificacion")).isEqualTo("V-200");
    }

    @Test
    void vacaDeInventarioInicialConPartosPreviosEsVacaYSumaPartos() {
        Map<String, Object> det = post(token, rutaFinca("/animales"), Map.of(
                "identificacion", "V-900", "sexo", "H", "origen", "INVENTARIO_INICIAL", "partosPrevios", 3));
        assertThat(animal(det).get("categoria")).isEqualTo("VACA");
        assertThat(det.get("numeroPartos")).isEqualTo(3);

        det = evento(idAnimal(det), Map.of("tipo", "PARTO", "fecha", haceDias(2)));
        assertThat(det.get("numeroPartos")).isEqualTo(4);

        // No aplica a machos ni a nacidos en la finca.
        assertThat(postFallido(token, rutaFinca("/animales"), Map.of(
                "identificacion", "T-900", "sexo", "M", "origen", "COMPRA", "partosPrevios", 1)))
                .isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void eventoTardioOfflineNoPisaElPesoMasReciente() {
        String id = idAnimal(crearVaca("V-300", null));
        evento(id, Map.of("tipo", "PESADA", "fecha", haceDias(5), "pesoKg", 450));
        // Llega después (sincronización offline) una pesada con fecha anterior:
        Map<String, Object> det = evento(id, Map.of("tipo", "PESADA", "fecha", haceDias(35), "pesoKg", 435));

        assertThat(animal(det).get("pesoActualKg")).isEqualTo(450.0);
        assertThat(det.get("gdpKgDia")).isEqualTo(0.5); // (450 - 435) / 30 días
    }

    @Test
    void reenviarElMismoEventoEsIdempotente() {
        String id = idAnimal(crearVaca("V-400", null));
        Map<String, Object> pesada = Map.of("id", UUID.randomUUID().toString(), "tipo", "PESADA",
                "fecha", haceDias(1), "pesoKg", 455);
        evento(id, pesada);
        Map<String, Object> det = evento(id, pesada);
        assertThat(eventos(det)).filteredOn(e -> "PESADA".equals(e.get("tipo"))).hasSize(1);
    }

    @Test
    void altaSinSenalConIdDeLaAppEsIdempotente() {
        String id = UUID.randomUUID().toString();
        Map<String, Object> body = new HashMap<>(Map.of("id", id, "identificacion", "v-600", "sexo", "H",
                "origen", "COMPRA", "fechaIngreso", haceDias(2), "pesoKg", 380));
        assertThat(idAnimal(post(token, rutaFinca("/animales"), body))).isEqualTo(id);
        // Un evento que iba detrás en la cola, con el id que generó la app.
        evento(id, Map.of("id", UUID.randomUUID().toString(), "tipo", "PESADA", "fecha", haceDias(1), "pesoKg", 390));

        // El reenvío (no llegó la respuesta) devuelve el mismo animal, sin duplicar el ingreso.
        Map<String, Object> det = post(token, rutaFinca("/animales"), body);
        assertThat(idAnimal(det)).isEqualTo(id);
        assertThat(eventos(det)).filteredOn(e -> "INGRESO".equals(e.get("tipo"))).hasSize(1);
        assertThat(animal(det).get("pesoActualKg")).isEqualTo(390.0);
        assertThat(getLista(token, rutaFinca("/animales"))).filteredOn(a -> "V-600".equals(a.get("identificacion")))
                .hasSize(1);

        // El mismo id con otro arete es otro animal: choca.
        body.put("identificacion", "V-601");
        assertThat(postFallido(token, rutaFinca("/animales"), body)).isEqualTo(HttpStatus.CONFLICT);
        // Sin id se sigue generando en el servidor.
        body.remove("id");
        assertThat(idAnimal(post(token, rutaFinca("/animales"), body))).isNotEqualTo(id);
    }

    @Test
    void anulacionRevierteElEfectoSinBorrarElEvento() {
        String id = idAnimal(crearVaca("V-500", null));
        Map<String, Object> det = evento(id, Map.of("tipo", "MUERTE", "fecha", haceDias(1),
                "datos", Map.of("causa", "error de carga")));
        assertThat(animal(det).get("estado")).isEqualTo("MUERTO");
        String muerteId = (String) eventos(det).getFirst().get("id");

        det = evento(id, Map.of("tipo", "ANULACION", "datos", Map.of("eventoId", muerteId, "motivo", "animal equivocado")));
        assertThat(animal(det).get("estado")).isEqualTo("ACTIVO");
        assertThat(eventos(det)).filteredOn(e -> muerteId.equals(e.get("id")))
                .singleElement().satisfies(e -> assertThat(e.get("anulado")).isEqualTo(true));
    }

    @Test
    void reglasDeNegocio() {
        Map<String, Object> toro = post(token, rutaFinca("/animales"), Map.of("identificacion", "T-1", "sexo", "M",
                "origen", "INVENTARIO_INICIAL", "fechaNacimiento", LocalDate.now().minusYears(4).toString()));
        String toroId = idAnimal(toro);
        assertThat(animal(toro).get("categoria")).isEqualTo("TORO");

        // Un macho no puede parir; una pesada exige peso; la identificación no se repite.
        assertThat(postFallido(token, "/api/animales/" + toroId + "/eventos", Map.of("tipo", "PARTO")))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(token, "/api/animales/" + toroId + "/eventos", Map.of("tipo", "PESADA")))
                .isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(token, rutaFinca("/animales"),
                Map.of("identificacion", "t-1", "sexo", "M", "origen", "COMPRA")))
                .isEqualTo(HttpStatus.CONFLICT);

        // Tras la venta no se aceptan eventos posteriores.
        evento(toroId, Map.of("tipo", "VENTA", "datos", Map.of("precioUsd", 1200, "comprador", "Frigorífico X")));
        assertThat(postFallido(token, "/api/animales/" + toroId + "/eventos",
                Map.of("tipo", "PESADA", "pesoKg", 600)))
                .isEqualTo(HttpStatus.CONFLICT);
        // Y deja de aparecer en el listado de activos.
        assertThat(getLista(token, rutaFinca("/animales"))).isEmpty();
        assertThat(getLista(token, rutaFinca("/animales?incluirBajas=true"))).hasSize(1);
    }

    @Test
    void otroClienteNoVeNiModificaLosAnimales() {
        String id = idAnimal(crearVaca("V-600", null));
        String tokenAjeno = tokenNuevoCliente("Vecino");

        assertThatThrownBy(() -> get(tokenAjeno, "/api/animales/" + id))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND));
        assertThat(postFallido(tokenAjeno, "/api/animales/" + id + "/eventos",
                Map.of("tipo", "PESADA", "pesoKg", 1)))
                .isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(postFallido(tokenAjeno, rutaFinca("/animales"),
                Map.of("identificacion", "X", "sexo", "M", "origen", "COMPRA")))
                .isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void laBaseDeDatosImpideEditarOBorrarEventosYAplicaRlsALaHypertable() {
        crearVaca("V-700", null);
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM evento_animal", Integer.class)).isZero();
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM animal", Integer.class)).isZero();
        assertThatThrownBy(() -> jdbcApp.update("UPDATE evento_animal SET observacion = 'x'"))
                .isInstanceOf(BadSqlGrammarException.class)
                .rootCause().hasMessageContaining("permission denied for table evento_animal");
        assertThatThrownBy(() -> jdbcApp.update("DELETE FROM evento_animal"))
                .isInstanceOf(BadSqlGrammarException.class)
                .rootCause().hasMessageContaining("permission denied for table evento_animal");
    }

    // ---------------------------------------------------------------- helpers

    private Map<String, Object> crearVaca(String identificacion, Object rodeoId) {
        Map<String, Object> body = new HashMap<>(Map.of(
                "identificacion", identificacion, "sexo", "H", "origen", "COMPRA",
                "fechaNacimiento", LocalDate.now().minusYears(3).toString(),
                "fechaIngreso", haceDias(400), "pesoKg", 420, "razaId", 1));
        if (rodeoId != null) {
            body.put("rodeoId", rodeoId);
        }
        return post(token, rutaFinca("/animales"), body);
    }

    private Map<String, Object> evento(String animalId, Map<String, Object> body) {
        return post(token, "/api/animales/" + animalId + "/eventos", body);
    }

    private String rutaFinca(String sufijo) {
        return "/api/establecimientos/" + establecimientoId + sufijo;
    }

    private static String haceDias(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> animal(Map<String, Object> detalle) {
        return (Map<String, Object>) detalle.get("animal");
    }

    private static String idAnimal(Map<String, Object> detalle) {
        return (String) animal(detalle).get("id");
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> eventos(Map<String, Object> detalle) {
        return (List<Map<String, Object>>) detalle.get("eventos");
    }
}
