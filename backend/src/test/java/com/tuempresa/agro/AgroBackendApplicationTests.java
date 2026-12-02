package com.tuempresa.agro;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.RestClient;
import org.testcontainers.containers.wait.strategy.Wait;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

/**
 * Fase 1 de punta a punta contra PostgreSQL real (PostGIS + TimescaleDB):
 * registro, login JWT, y aislamiento entre clientes vía RLS.
 *
 * <p>La app se conecta como agro_app (sin BYPASSRLS); Flyway como superusuario.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Testcontainers
class AgroBackendApplicationTests {

    @Container
    static final PostgreSQLContainer DB = new PostgreSQLContainer(
            DockerImageName.parse("timescale/timescaledb-ha:pg17").asCompatibleSubstituteFor("postgres"))
            .withUsername("postgres")
            .withPassword("postgres")
            .withDatabaseName("agro")
            .waitingFor(Wait.forLogMessage(".*database system is ready to accept connections.*", 2));

    @DynamicPropertySource
    static void props(DynamicPropertyRegistry r) {
        r.add("spring.datasource.url", DB::getJdbcUrl);
        r.add("spring.datasource.username", () -> "agro_app");
        r.add("spring.datasource.password", () -> "agro_app_test");
        r.add("spring.flyway.user", DB::getUsername);
        r.add("spring.flyway.password", DB::getPassword);
    }

    private static final ParameterizedTypeReference<Map<String, Object>> MAPA = new ParameterizedTypeReference<>() {
    };
    private static final ParameterizedTypeReference<List<Map<String, Object>>> LISTA = new ParameterizedTypeReference<>() {
    };

    @Value("${local.server.port}")
    int puerto;

    /** Conexión de la app (rol agro_app): sujeta a RLS. */
    @Autowired
    JdbcTemplate jdbcApp;

    RestClient http;

    @BeforeEach
    void setUp() {
        http = RestClient.create("http://localhost:" + puerto);
    }

    @Test
    void registroLoginYPerfil() {
        String email = "ana+" + UUID.randomUUID() + "@finca.ve";
        Map<String, Object> sesion = registrar("Hato La Esperanza", "j123456789", email);
        assertThat(sesion.get("token")).isNotNull();
        assertThat(((Map<?, ?>) sesion.get("usuario")).get("rol")).isEqualTo("ADMIN");

        Map<String, Object> login = http.post().uri("/api/auth/login")
                .body(Map.of("email", email.toUpperCase(), "password", "clave-segura-1"))
                .retrieve().body(MAPA);
        String token = (String) login.get("token");

        Map<String, Object> yo = http.get().uri("/api/auth/yo")
                .header("Authorization", "Bearer " + token)
                .retrieve().body(MAPA);
        assertThat(((Map<?, ?>) yo.get("cliente")).get("nombre")).isEqualTo("Hato La Esperanza");
    }

    @Test
    void loginConClaveIncorrectaDa401() {
        String email = "luis+" + UUID.randomUUID() + "@finca.ve";
        registrar("Finca El Samán", null, email);
        assertThatThrownBy(() -> http.post().uri("/api/auth/login")
                .body(Map.of("email", email, "password", "incorrecta"))
                .retrieve().toBodilessEntity())
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED));
    }

    @Test
    void sinTokenDa401() {
        assertThatThrownBy(() -> http.get().uri("/api/establecimientos").retrieve().toBodilessEntity())
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED));
    }

    @Test
    void cadaClienteSoloVeSusEstablecimientos() {
        String tokenA = (String) registrar("Agropecuaria A", null, "a+" + UUID.randomUUID() + "@x.ve").get("token");
        String tokenB = (String) registrar("Agropecuaria B", null, "b+" + UUID.randomUUID() + "@x.ve").get("token");

        http.post().uri("/api/establecimientos")
                .header("Authorization", "Bearer " + tokenA)
                .body(Map.of("nombre", "Hato A1", "tipoBiomaId", 1, "estado", "Apure",
                        "superficieHa", 1500, "latitud", 7.89, "longitud", -67.47))
                .retrieve().toBodilessEntity();

        List<Map<String, Object>> deA = listar(tokenA);
        List<Map<String, Object>> deB = listar(tokenB);
        assertThat(deA).extracting(m -> m.get("nombre")).containsExactly("Hato A1");
        assertThat(deA.getFirst().get("latitud")).isEqualTo(7.89);
        assertThat(deB).isEmpty();
    }

    @Test
    void laRlsBloqueaConsultasSinTenantAunqueHayaDatos() {
        registrar("Cliente RLS", null, "rls+" + UUID.randomUUID() + "@x.ve");
        // Consulta directa con el rol de la app, sin fijar app.current_cliente_id:
        Integer clientesVisibles = jdbcApp.queryForObject("SELECT count(*) FROM cliente", Integer.class);
        Integer usuariosVisibles = jdbcApp.queryForObject("SELECT count(*) FROM usuario", Integer.class);
        assertThat(clientesVisibles).isZero();
        assertThat(usuariosVisibles).isZero();
    }

    private Map<String, Object> registrar(String cliente, String rif, String email) {
        Map<String, Object> body = new java.util.HashMap<>(Map.of(
                "nombreCliente", cliente, "tipo", "PRODUCTOR", "nombre", "Titular",
                "email", email, "password", "clave-segura-1"));
        if (rif != null) {
            body.put("rif", rif);
        }
        return http.post().uri("/api/auth/registro").body(body).retrieve().body(MAPA);
    }

    private List<Map<String, Object>> listar(String token) {
        return http.get().uri("/api/establecimientos")
                .header("Authorization", "Bearer " + token)
                .retrieve().body(LISTA);
    }
}
