package com.tuempresa.agro.tenant;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

class UsuariosIntegracionTest extends IntegracionBase {

    @Test
    void elAdminInvitaUnOperadorQueSoloVeSuFincaYCambiaLaClaveAlEntrar() {
        String admin = tokenNuevoCliente("Hato Usuarios");
        String finca1 = id(post(admin, "/api/establecimientos", Map.of("nombre", "La Uno")));
        String finca2 = id(post(admin, "/api/establecimientos", Map.of("nombre", "La Dos")));
        String email = "op+" + UUID.randomUUID() + "@x.ve";

        var creado = post(admin, "/api/usuarios", Map.of(
                "nombre", "Juan Operador", "email", email, "rol", "OPERADOR", "establecimientoIds", List.of(finca1)));
        String clave = (String) creado.get("claveTemporal");
        assertThat(clave).hasSize(10);
        @SuppressWarnings("unchecked")
        var usuario = (Map<String, Object>) creado.get("usuario");
        assertThat(usuario.get("debeCambiarClave")).isEqualTo(true);

        // Entra con la clave temporal: la app sabe que debe cambiarla.
        var sesion = login(email, clave);
        @SuppressWarnings("unchecked")
        var info = (Map<String, Object>) sesion.get("usuario");
        assertThat(info.get("debeCambiarClave")).isEqualTo(true);
        String op = (String) sesion.get("token");

        // Solo ve la finca asignada; la otra responde 404.
        assertThat(getLista(op, "/api/establecimientos")).extracting(e -> e.get("id")).containsExactly(finca1);
        assertThat(estadoGet(op, "/api/establecimientos/" + finca2 + "/animales")).isEqualTo(HttpStatus.NOT_FOUND);
        // No administra usuarios.
        assertThat(estadoGet(op, "/api/usuarios")).isEqualTo(HttpStatus.FORBIDDEN);

        // Cambia la clave: recibe un token nuevo y el viejo deja de valer.
        var nueva = post(op, "/api/auth/clave", Map.of("actual", clave, "nueva", "mi-clave-nueva"));
        String op2 = (String) nueva.get("token");
        assertThat(estadoGet(op, "/api/auth/yo")).isEqualTo(HttpStatus.UNAUTHORIZED);
        @SuppressWarnings("unchecked")
        var yo = (Map<String, Object>) get(op2, "/api/auth/yo").get("usuario");
        assertThat(yo.get("debeCambiarClave")).isEqualTo(false);
        assertThat(login(email, "mi-clave-nueva").get("token")).isNotNull();
    }

    @Test
    void cambiarRolODesactivarCierraLasSesionesAlMomento() {
        String admin = tokenNuevoCliente("Hato Revocar");
        String finca = id(post(admin, "/api/establecimientos", Map.of("nombre", "La Única")));
        String email = "c+" + UUID.randomUUID() + "@x.ve";
        var creado = post(admin, "/api/usuarios", Map.of(
                "nombre", "Ana Consulta", "email", email, "rol", "CONSULTA", "establecimientoIds", List.of(finca)));
        String clave = (String) creado.get("claveTemporal");
        String uid = (String) ((Map<?, ?>) creado.get("usuario")).get("id");
        String consulta = (String) login(email, clave).get("token");

        // CONSULTA no escribe.
        assertThat(postFallido(consulta, "/api/establecimientos/" + finca + "/animales",
                Map.of("identificacion", "X-1", "sexo", "H", "origen", "COMPRA"))).isEqualTo(HttpStatus.FORBIDDEN);

        // Pasa a GERENTE: el token viejo (rol CONSULTA) ya no sirve; al volver a entrar ve todo.
        put(admin, "/api/usuarios/" + uid, Map.of("rol", "GERENTE", "activo", true));
        assertThat(estadoGet(consulta, "/api/establecimientos")).isEqualTo(HttpStatus.UNAUTHORIZED);
        String gerente = (String) login(email, clave).get("token");
        assertThat(getLista(gerente, "/api/establecimientos")).hasSize(1);

        // Desactivado: fuera al instante y no puede volver a entrar.
        put(admin, "/api/usuarios/" + uid, Map.of("rol", "GERENTE", "activo", false));
        assertThat(estadoGet(gerente, "/api/establecimientos")).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(loginFallido(email, clave)).isEqualTo(HttpStatus.UNAUTHORIZED);

        // Reactivado con clave nueva.
        put(admin, "/api/usuarios/" + uid, Map.of("rol", "OPERADOR", "activo", true, "establecimientoIds", List.of(finca)));
        String otra = (String) post(admin, "/api/usuarios/" + uid + "/clave-temporal", Map.of()).get("claveTemporal");
        assertThat(loginFallido(email, clave)).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(login(email, otra).get("token")).isNotNull();

        var lista = getLista(admin, "/api/usuarios");
        assertThat(lista).hasSize(2);
        assertThat(lista).filteredOn(u -> u.get("id").equals(uid)).singleElement()
                .satisfies(u -> {
                    assertThat(u.get("rol")).isEqualTo("OPERADOR");
                    assertThat(u.get("establecimientoIds")).isEqualTo(List.of(finca));
                    assertThat(u.get("debeCambiarClave")).isEqualTo(true);
                });
    }

    @Test
    void reglas() {
        String admin = tokenNuevoCliente("Hato Reglas");
        String finca = id(post(admin, "/api/establecimientos", Map.of("nombre", "Propia")));
        String ajena = id(post(tokenNuevoCliente("Vecino"), "/api/establecimientos", Map.of("nombre", "Ajena")));

        // Un solo ADMIN; OPERADOR sin fincas; finca de otro cliente; email repetido.
        assertThat(postFallido(admin, "/api/usuarios", nuevo("x1", "ADMIN", List.of()))).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(admin, "/api/usuarios", nuevo("x2", "OPERADOR", List.of()))).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(postFallido(admin, "/api/usuarios", nuevo("x3", "OPERADOR", List.of(ajena)))).isEqualTo(HttpStatus.BAD_REQUEST);
        String email = "dup+" + UUID.randomUUID() + "@x.ve";
        var ok = new HashMap<>(nuevo("x4", "OPERADOR", List.of(finca)));
        ok.put("email", email);
        post(admin, "/api/usuarios", ok);
        assertThat(postFallido(admin, "/api/usuarios", ok)).isEqualTo(HttpStatus.CONFLICT);

        // El admin no se modifica a sí mismo (la cuenta no queda sin dueño).
        @SuppressWarnings("unchecked")
        String adminId = (String) ((Map<String, Object>) get(admin, "/api/auth/yo").get("usuario")).get("id");
        assertThat(putFallido(admin, "/api/usuarios/" + adminId, Map.of("rol", "GERENTE", "activo", false)))
                .isEqualTo(HttpStatus.CONFLICT);

        // Otro cliente no ve ni toca estos usuarios.
        String vecino = tokenNuevoCliente("Otro");
        String uid = (String) getLista(admin, "/api/usuarios").stream()
                .filter(u -> u.get("email").equals(email)).findFirst().orElseThrow().get("id");
        assertThat(putFallido(vecino, "/api/usuarios/" + uid, Map.of("rol", "GERENTE", "activo", true)))
                .isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(getLista(vecino, "/api/usuarios")).hasSize(1);
    }

    private static Map<String, Object> nuevo(String nombre, String rol, List<String> fincas) {
        return Map.of("nombre", nombre, "email", nombre + "+" + UUID.randomUUID() + "@x.ve", "rol", rol,
                "establecimientoIds", fincas);
    }

    private static String id(Map<String, Object> m) {
        return (String) m.get("id");
    }

    private Map<String, Object> login(String email, String clave) {
        return http.post().uri("/api/auth/login").body(Map.of("email", email, "password", clave)).retrieve().body(MAPA);
    }

    private HttpStatusCode loginFallido(String email, String clave) {
        try {
            login(email, clave);
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error al iniciar sesión");
    }

    private void put(String token, String uri, Object body) {
        http.put().uri(uri).header("Authorization", "Bearer " + token).body(body).retrieve().toBodilessEntity();
    }

    private HttpStatusCode putFallido(String token, String uri, Object body) {
        try {
            put(token, uri, body);
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error HTTP en PUT " + uri);
    }

    private HttpStatusCode estadoGet(String token, String uri) {
        try {
            http.get().uri(uri).header("Authorization", "Bearer " + token).retrieve().toBodilessEntity();
            return HttpStatus.OK;
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
    }
}
