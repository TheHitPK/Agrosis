package com.tuempresa.agro;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.web.client.HttpClientErrorException;

/** Fase 1: registro, login JWT y aislamiento entre clientes vía RLS. */
class AgroBackendApplicationTests extends IntegracionBase {

    @Test
    void registroLoginYPerfil() {
        String email = "ana+" + UUID.randomUUID() + "@finca.ve";
        Map<String, Object> sesion = registrar("Hato La Esperanza", "j123456789", email);
        assertThat(sesion.get("token")).isNotNull();
        assertThat(((Map<?, ?>) sesion.get("usuario")).get("rol")).isEqualTo("ADMIN");

        Map<String, Object> login = http.post().uri("/api/auth/login")
                .body(Map.of("email", email.toUpperCase(), "password", "clave-segura-1"))
                .retrieve().body(MAPA);

        Map<String, Object> yo = get((String) login.get("token"), "/api/auth/yo");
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
        String tokenA = tokenNuevoCliente("Agropecuaria A");
        String tokenB = tokenNuevoCliente("Agropecuaria B");

        post(tokenA, "/api/establecimientos", Map.of("nombre", "Hato A1", "tipoBiomaId", 1, "estado", "Apure",
                "superficieHa", 1500, "latitud", 7.89, "longitud", -67.47));

        List<Map<String, Object>> deA = getLista(tokenA, "/api/establecimientos");
        List<Map<String, Object>> deB = getLista(tokenB, "/api/establecimientos");
        assertThat(deA).extracting(m -> m.get("nombre")).containsExactly("Hato A1");
        assertThat(deA.getFirst().get("latitud")).isEqualTo(7.89);
        assertThat(deB).isEmpty();
    }

    @Test
    void laRlsBloqueaConsultasSinTenantAunqueHayaDatos() {
        tokenNuevoCliente("Cliente RLS");
        // Consulta directa con el rol de la app, sin fijar app.current_cliente_id:
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM cliente", Integer.class)).isZero();
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM usuario", Integer.class)).isZero();
    }
}
