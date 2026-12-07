package com.tuempresa.agro;

import java.time.Duration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.context.annotation.Primary;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.ia.EstimadorPesoFoto;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.HttpStatusCode;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.RestClient;
import org.testcontainers.containers.wait.strategy.Wait;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

/**
 * Base de los tests de integración: un único PostgreSQL (PostGIS + TimescaleDB)
 * compartido por todas las clases, y el contexto de Spring reutilizado.
 *
 * <p>La app se conecta como agro_app (sin BYPASSRLS); Flyway como superusuario.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(IntegracionBase.IaFalsa.class)
public abstract class IntegracionBase {

    /**
     * Lo que responde el servicio de IA falso en la próxima foto. Null = la foto
     * "no sirve" (422). Lo fijan los tests que lo usan.
     */
    protected static volatile EstimadorPesoFoto.MedicionFoto medicionIa;

    /** Reemplaza al servicio de IA real (Python) en todos los tests: mismo contexto para todas las clases. */
    @TestConfiguration
    static class IaFalsa {
        @Bean
        @Primary
        EstimadorPesoFoto estimadorPesoFalso() {
            return (foto, nombre) -> {
                var m = medicionIa;
                if (m == null) {
                    throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT,
                            "No se encontró la tarjeta de referencia.");
                }
                return m;
            };
        }
    }

    static final PostgreSQLContainer DB = new PostgreSQLContainer(
            DockerImageName.parse("timescale/timescaledb-ha:pg17").asCompatibleSubstituteFor("postgres"))
            .withUsername("postgres")
            .withPassword("postgres")
            .withDatabaseName("agro")
            .waitingFor(Wait.forLogMessage(".*database system is ready to accept connections.*", 2)
                    // Normalmente ~15 s; margen para cuando Docker está ocupado.
                    .withStartupTimeout(Duration.ofMinutes(3)));

    static {
        DB.start(); // se detiene al terminar la JVM (Ryuk)
    }

    @DynamicPropertySource
    static void props(DynamicPropertyRegistry r) {
        r.add("spring.datasource.url", DB::getJdbcUrl);
        r.add("spring.datasource.username", () -> "agro_app");
        r.add("spring.datasource.password", () -> "agro_app_test");
        r.add("spring.flyway.user", DB::getUsername);
        r.add("spring.flyway.password", DB::getPassword);
        r.add("agro.archivos.directorio", () -> ARCHIVOS.toString());
    }

    /** Fotos de los tests: carpeta temporal, no la de desarrollo. */
    static final java.nio.file.Path ARCHIVOS;

    static {
        try {
            ARCHIVOS = java.nio.file.Files.createTempDirectory("agro-archivos-test");
        } catch (java.io.IOException e) {
            throw new java.io.UncheckedIOException(e);
        }
    }

    protected static final ParameterizedTypeReference<Map<String, Object>> MAPA = new ParameterizedTypeReference<>() {
    };
    protected static final ParameterizedTypeReference<List<Map<String, Object>>> LISTA =
            new ParameterizedTypeReference<>() {
            };

    @Value("${local.server.port}")
    int puerto;

    /** Conexión con el rol de la app (agro_app): sujeta a RLS y a sus permisos. */
    @Autowired
    protected JdbcTemplate jdbcApp;

    protected RestClient http;

    @BeforeEach
    void prepararCliente() {
        http = RestClient.create("http://localhost:" + puerto);
    }

    /** Registra un cliente nuevo y devuelve la sesión (token, usuario, cliente). */
    protected Map<String, Object> registrar(String cliente, String rif, String email) {
        Map<String, Object> body = new HashMap<>(Map.of(
                "nombreCliente", cliente, "tipo", "PRODUCTOR", "nombre", "Titular",
                "email", email, "password", "clave-segura-1"));
        if (rif != null) {
            body.put("rif", rif);
        }
        return http.post().uri("/api/auth/registro").body(body).retrieve().body(MAPA);
    }

    /** Registra un cliente con email aleatorio y devuelve solo el token. */
    protected String tokenNuevoCliente(String nombre) {
        return (String) registrar(nombre, null, "u+" + UUID.randomUUID() + "@x.ve").get("token");
    }

    protected Map<String, Object> get(String token, String uri) {
        return http.get().uri(uri).header("Authorization", "Bearer " + token).retrieve().body(MAPA);
    }

    protected List<Map<String, Object>> getLista(String token, String uri) {
        return http.get().uri(uri).header("Authorization", "Bearer " + token).retrieve().body(LISTA);
    }

    protected Map<String, Object> post(String token, String uri, Object body) {
        return http.post().uri(uri).header("Authorization", "Bearer " + token).body(body).retrieve().body(MAPA);
    }

    /** Ejecuta un POST que debe fallar y devuelve el código HTTP. */
    protected HttpStatusCode postFallido(String token, String uri, Object body) {
        try {
            post(token, uri, body);
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error HTTP en POST " + uri);
    }

    /** Ejecuta un GET que debe fallar y devuelve el código HTTP. */
    protected HttpStatusCode getFallido(String token, String uri) {
        try {
            get(token, uri);
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error HTTP en GET " + uri);
    }
}
