package com.tuempresa.agro.activos;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

class ActivosIntegracionTest extends IntegracionBase {

    private static String hace(int dias) {
        return Instant.now().minus(dias, ChronoUnit.DAYS).toString();
    }

    private static double num(Object v) {
        return ((Number) v).doubleValue();
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> activo(Map<String, Object> detalle) {
        return (Map<String, Object>) detalle.get("activo");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> alquiler(Map<String, Object> detalle) {
        return (Map<String, Object>) detalle.get("alquiler");
    }

    private Map<String, Object> registrar(String t, String activo, Map<String, Object> cuerpo) {
        Map<String, Object> m = new HashMap<>(cuerpo);
        m.putIfAbsent("id", UUID.randomUUID().toString());
        return post(t, "/api/activos/" + activo + "/registros", m);
    }

    private HttpStatusCode estadoGet(String t, String uri) {
        try {
            http.get().uri(uri).header("Authorization", "Bearer " + t).retrieve().toBodilessEntity();
            return HttpStatus.OK;
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
    }

    private HttpStatusCode putFallido(String t, String uri, Object cuerpo) {
        try {
            http.put().uri(uri).header("Authorization", "Bearer " + t).body(cuerpo).retrieve().toBodilessEntity();
        } catch (HttpClientErrorException e) {
            return e.getStatusCode();
        }
        throw new AssertionError("Se esperaba un error HTTP en PUT " + uri);
    }

    @Test
    @SuppressWarnings("unchecked")
    void depreciacionYTrasladoAOtraFinca() {
        String t = tokenNuevoCliente("Hato Depreciación");
        String f1 = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Uno")).get("id");
        String f2 = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Dos")).get("id");
        LocalDate hoy = LocalDate.now(AlquilerService.ZONA);

        // 10.000 USD, residual 1.000, 9 años: 1.000 por año; con 3 años de uso van ~3.000.
        String bomba = UUID.randomUUID().toString();
        post(t, "/api/establecimientos/" + f1 + "/activos", Map.of("id", bomba, "nombre", "Bomba", "tipo", "BOMBA",
                "valorUsd", 10000, "valorResidualUsd", 1000, "vidaUtilAnios", 9,
                "fechaAdquisicion", hoy.minusYears(3).toString()));
        var a = activo(get(t, "/api/activos/" + bomba));
        assertThat(num(a.get("depreciacionAnualUsd"))).isEqualTo(1000.0);
        assertThat(num(a.get("depreciacionAcumuladaUsd"))).isBetween(2990.0, 3010.0);
        assertThat(num(a.get("valorLibrosUsd"))).isEqualTo(10000 - num(a.get("depreciacionAcumuladaUsd")));
        // Vieja: no baja del residual. Sin vida útil no se calcula. Residual mayor que el valor: 400.
        var panel = post(t, "/api/establecimientos/" + f1 + "/activos", Map.of("nombre", "Planta vieja",
                "tipo", "PLANTA_ELECTRICA", "valorUsd", 5000, "vidaUtilAnios", 5,
                "fechaAdquisicion", hoy.minusYears(20).toString()));
        var vieja = ((List<Map<String, Object>>) panel.get("activos")).stream()
                .filter(x -> "Planta vieja".equals(x.get("nombre"))).findFirst().orElseThrow();
        assertThat(num(vieja.get("valorLibrosUsd"))).isEqualTo(0.0);
        assertThat(postFallido(t, "/api/establecimientos/" + f1 + "/activos", Map.of("nombre", "X", "tipo", "OTRO",
                "valorUsd", 100, "valorResidualUsd", 200))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Traslado a la otra finca: queda en la bitácora y cambia de panel.
        String tras = "/api/activos/" + bomba + "/traslado";
        assertThat(postFallido(t, tras, Map.of("establecimientoId", f1))).isEqualTo(HttpStatus.BAD_REQUEST);
        var d = post(t, tras, Map.of("establecimientoId", f2));
        assertThat(activo(d).get("establecimientoId")).isEqualTo(f2);
        var registro = ((List<Map<String, Object>>) d.get("registros")).getFirst();
        assertThat(registro).containsEntry("tipo", "TRASLADO").containsEntry("descripcion", "De La Uno a La Dos");
        assertThat((List<?>) get(t, "/api/establecimientos/" + f1 + "/activos").get("activos")).hasSize(1);
        assertThat((List<?>) get(t, "/api/establecimientos/" + f2 + "/activos").get("activos")).hasSize(1);
        // El traslado no se anula ni se carga por la bitácora.
        assertThat(postFallido(t, "/api/activos/registros/" + registro.get("id") + "/anular", Map.of()))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(postFallido(t, "/api/activos/" + bomba + "/registros", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "TRASLADO"))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Alquilada en la finca nueva no se mueve; tampoco si el nombre está ocupado en el destino.
        String vecino = (String) post(t, "/api/contactos", Map.of("tipo", "AMBOS", "nombre", "Vecino")).get("id");
        assertThat(postFallido(t, "/api/establecimientos/" + f1 + "/alquileres", Map.of("sentido", "DADO",
                "objeto", "MAQUINARIA", "activoId", bomba, "contactoId", vecino, "descripcion", "Bomba",
                "modalidad", "DIA", "tarifaUsd", 10, "inicio", hoy.toString()))).isEqualTo(HttpStatus.BAD_REQUEST);
        post(t, "/api/establecimientos/" + f2 + "/alquileres", Map.of("sentido", "DADO", "objeto", "MAQUINARIA",
                "activoId", bomba, "contactoId", vecino, "descripcion", "Bomba", "modalidad", "DIA", "tarifaUsd", 10,
                "inicio", hoy.toString()));
        assertThat(postFallido(t, tras, Map.of("establecimientoId", f1))).isEqualTo(HttpStatus.CONFLICT);
        String otra = UUID.randomUUID().toString();
        post(t, "/api/establecimientos/" + f2 + "/activos", Map.of("id", otra, "nombre", "Planta vieja", "tipo", "OTRO"));
        assertThat(postFallido(t, "/api/activos/" + otra + "/traslado", Map.of("establecimientoId", f1)))
                .isEqualTo(HttpStatus.CONFLICT);
    }

    @Test
    void maquinariaConBitacoraServicioYAlquileres() {
        String t = tokenNuevoCliente("Hato Maquinaria");
        String finca = (String) post(t, "/api/establecimientos", Map.of("nombre", "La Trinidad")).get("id");
        String base = "/api/establecimientos/" + finca;

        // Tractor con horómetro en 1.200 h, servicio cada 250 h o 180 días.
        String tractor = UUID.randomUUID().toString();
        Map<String, Object> alta = Map.of("id", tractor, "nombre", "Tractor 2", "tipo", "TRACTOR", "marca", "John Deere",
                "modelo", "5075E", "medidor", "HORAS", "lecturaInicial", 1200, "servicioCada", 250,
                "servicioCadaDias", 180, "valorUsd", 38000);
        var panel = post(t, base + "/activos", alta);
        post(t, base + "/activos", alta); // reintento: no duplica
        post(t, base + "/activos", Map.of("nombre", "Tractor 10", "tipo", "TRACTOR"));
        @SuppressWarnings("unchecked")
        var lista = (List<Map<String, Object>>) post(t, base + "/activos",
                Map.of("nombre", "Motobomba", "tipo", "BOMBA")).get("activos");
        assertThat(lista).extracting(a -> a.get("nombre")).containsExactly("Motobomba", "Tractor 2", "Tractor 10");
        assertThat(postFallido(t, base + "/activos", Map.of("nombre", "tractor 2", "tipo", "OTRO")))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(((List<?>) panel.get("activos"))).hasSize(1);

        // Bitácora: uso, combustible y otro uso. Lectura 1.440 → faltan 10 h para el servicio (≤ 10 %): PRONTO.
        registrar(t, tractor, Map.of("tipo", "USO", "fecha", hace(20), "lectura", 1300, "descripcion", "Rastra potrero 3"));
        String carga = UUID.randomUUID().toString();
        registrar(t, tractor, Map.of("id", carga, "tipo", "COMBUSTIBLE", "fecha", hace(20), "lectura", 1300, "litros", 60));
        registrar(t, tractor, Map.of("id", carga, "tipo", "COMBUSTIBLE", "fecha", hace(20), "litros", 60)); // reintento
        var ficha = registrar(t, tractor, Map.of("tipo", "USO", "fecha", hace(2), "lectura", 1440));
        var a = activo(ficha);
        assertThat(num(a.get("lecturaActual"))).isEqualTo(1440.0);
        assertThat(num(a.get("proximoServicioLectura"))).isEqualTo(1450.0);
        assertThat(a.get("servicio")).isEqualTo("PRONTO");
        assertThat(num(a.get("uso30"))).isEqualTo(240.0);
        assertThat(num(a.get("litros30"))).isEqualTo(60.0);
        assertThat(num(a.get("consumo"))).isEqualTo(0.25);
        assertThat((List<?>) ficha.get("registros")).hasSize(3);

        // El horómetro no retrocede; el combustible lleva litros.
        assertThat(postFallido(t, "/api/activos/" + tractor + "/registros",
                Map.of("id", UUID.randomUUID().toString(), "tipo", "USO", "lectura", 1400))).isEqualTo(HttpStatus.CONFLICT);
        assertThat(postFallido(t, "/api/activos/" + tractor + "/registros",
                Map.of("id", UUID.randomUUID().toString(), "tipo", "USO", "fecha", hace(25), "lectura", 1350)))
                .isEqualTo(HttpStatus.CONFLICT);
        assertThat(postFallido(t, "/api/activos/" + tractor + "/registros",
                Map.of("id", UUID.randomUUID().toString(), "tipo", "COMBUSTIBLE"))).isEqualTo(HttpStatus.BAD_REQUEST);

        // Falla → en reparación. El servicio a las 1.450 h lo deja operativo y al día (próximo a las 1.700).
        a = activo(registrar(t, tractor, Map.of("tipo", "FALLA", "fecha", hace(1), "descripcion", "Pierde aceite")));
        assertThat(a.get("estado")).isEqualTo("EN_REPARACION");
        assertThat(a.get("falla")).isEqualTo("Pierde aceite");
        assertThat(get(t, base + "/activos").get("enReparacion")).isEqualTo(1);
        String servicio = UUID.randomUUID().toString();
        a = activo(registrar(t, tractor, Map.of("id", servicio, "tipo", "MANTENIMIENTO", "lectura", 1450,
                "descripcion", "Cambio de aceite y filtros")));
        assertThat(a.get("estado")).isEqualTo("OPERATIVO");
        assertThat(a.get("servicio")).isEqualTo("AL_DIA");
        assertThat(num(a.get("proximoServicioLectura"))).isEqualTo(1700.0);
        assertThat(a.get("proximoServicioFecha")).isEqualTo(LocalDate.now(AlquilerService.ZONA).plusDays(180).toString());

        // Anular el servicio lo devuelve a reparación y con el servicio pendiente.
        a = activo(post(t, "/api/activos/registros/" + servicio + "/anular", Map.of("motivo", "Era de otro tractor")));
        assertThat(a.get("estado")).isEqualTo("EN_REPARACION");
        assertThat(a.get("servicio")).isEqualTo("PRONTO");
        assertThat(num(a.get("lecturaActual"))).isEqualTo(1440.0);

        // ------------------------------------------------------------ alquileres
        String vecino = (String) post(t, "/api/contactos", Map.of("tipo", "AMBOS", "nombre", "Hacienda El Vecino")).get("id");
        LocalDate hoy = LocalDate.now(AlquilerService.ZONA);

        // El tractor dado por hora: 8 h × 35 = 280; cobrados 200 → faltan 80.
        String alqTractor = UUID.randomUUID().toString();
        var det = post(t, base + "/alquileres", Map.of("id", alqTractor, "sentido", "DADO", "objeto", "MAQUINARIA",
                "activoId", tractor, "contactoId", vecino, "descripcion", "Tractor con operador", "modalidad", "HORA",
                "tarifaUsd", 35, "inicio", hoy.minusDays(5).toString()));
        assertThat(alquiler(det).get("estado")).isEqualTo("VIGENTE");
        assertThat(alquiler(det).get("bien")).isEqualTo("Tractor 2");
        String uri = "/api/alquileres/" + alqTractor + "/movimientos";
        post(t, uri, Map.of("id", UUID.randomUUID().toString(), "tipo", "CARGO", "cantidad", 8,
                "fecha", hoy.minusDays(3).toString()));
        det = post(t, uri, Map.of("id", UUID.randomUUID().toString(), "tipo", "PAGO", "montoUsd", 200,
                "referencia", "Zelle 0012"));
        assertThat(num(alquiler(det).get("devengadoUsd"))).isEqualTo(280.0);
        assertThat(num(alquiler(det).get("saldoUsd"))).isEqualTo(80.0);
        assertThat((List<?>) det.get("movimientos")).hasSize(2);
        assertThat(postFallido(t, uri, Map.of("id", UUID.randomUUID().toString(), "tipo", "PAGO")))
                .isEqualTo(HttpStatus.BAD_REQUEST);

        // No se alquila dos veces a la vez, ni se da de baja mientras está alquilado.
        assertThat(postFallido(t, base + "/alquileres", Map.of("sentido", "DADO", "objeto", "MAQUINARIA",
                "activoId", tractor, "contactoId", vecino, "descripcion", "Otra vez", "modalidad", "DIA",
                "tarifaUsd", 100, "inicio", hoy.toString()))).isEqualTo(HttpStatus.CONFLICT);
        assertThat(putFallido(t, "/api/activos/" + tractor, Map.of("nombre", "Tractor 2", "tipo", "TRACTOR",
                "medidor", "HORAS", "lecturaInicial", 1200, "activo", false))).isEqualTo(HttpStatus.CONFLICT);
        var enPanel = ((List<Map<String, Object>>) get(t, base + "/activos").get("activos")).stream()
                .filter(x -> x.get("id").equals(tractor)).findFirst().orElseThrow();
        assertThat(enPanel.get("alquiladoA")).isEqualTo("Hacienda El Vecino");

        // Pastaje: 50 cabezas × 8 USD al mes, 3 meses iniciados = 1.200.
        det = post(t, base + "/alquileres", Map.of("sentido", "DADO", "objeto", "PASTAJE", "contactoId", vecino,
                "descripcion", "Novillos del vecino", "modalidad", "MES", "tarifaUsd", 8, "cantidad", 50,
                "inicio", hoy.minusMonths(2).minusDays(3).toString()));
        assertThat(alquiler(det).get("periodos")).isEqualTo(3);
        assertThat(num(alquiler(det).get("devengadoUsd"))).isEqualTo(1200.0);

        // Tomado por día: 5 días × 40 = 200, ya terminado. Otro tomado y anulado no cuenta.
        det = post(t, base + "/alquileres", Map.of("sentido", "TOMADO", "objeto", "MAQUINARIA", "contactoId", vecino,
                "descripcion", "Retroexcavadora", "modalidad", "DIA", "tarifaUsd", 40,
                "inicio", hoy.minusDays(9).toString(), "fin", hoy.minusDays(5).toString()));
        assertThat(alquiler(det).get("estado")).isEqualTo("TERMINADO");
        assertThat(num(alquiler(det).get("devengadoUsd"))).isEqualTo(200.0);
        String anulado = (String) alquiler(post(t, base + "/alquileres", Map.of("sentido", "TOMADO", "objeto", "OTRO",
                "contactoId", vecino, "descripcion", "Error", "modalidad", "FIJO", "tarifaUsd", 500,
                "inicio", hoy.toString()))).get("id");
        post(t, "/api/alquileres/" + anulado + "/anular", Map.of("motivo", "Cargado por error"));
        // Un activo solo se indica cuando la finca lo da.
        assertThat(postFallido(t, base + "/alquileres", Map.of("sentido", "TOMADO", "objeto", "MAQUINARIA",
                "activoId", tractor, "contactoId", vecino, "descripcion", "x", "modalidad", "DIA", "tarifaUsd", 1,
                "inicio", hoy.toString()))).isEqualTo(HttpStatus.BAD_REQUEST);

        var alqs = get(t, base + "/alquileres");
        assertThat(num(alqs.get("porCobrarUsd"))).isEqualTo(1280.0);
        assertThat(num(alqs.get("porPagarUsd"))).isEqualTo(200.0);
        @SuppressWarnings("unchecked")
        var estados = ((List<Map<String, Object>>) alqs.get("alquileres")).stream().map(x -> x.get("estado")).toList();
        assertThat(estados).containsExactly("VIGENTE", "VIGENTE", "TERMINADO", "ANULADO");

        // Terminar el alquiler del tractor ayer: deja de figurar como alquilado y se puede dar de baja.
        post(t, "/api/alquileres/" + alqTractor + "/movimientos", Map.of("id", UUID.randomUUID().toString(),
                "tipo", "PAGO", "montoUsd", 80));
        http.put().uri("/api/alquileres/" + alqTractor + "/fin").header("Authorization", "Bearer " + t)
                .body(Map.of("fin", hoy.minusDays(1).toString())).retrieve().toBodilessEntity();
        var fichaTractor = get(t, "/api/activos/" + tractor);
        assertThat(activo(fichaTractor).get("alquiladoA")).isNull();
        assertThat((List<?>) fichaTractor.get("alquileres")).hasSize(1);

        // El balance de finanzas cuenta lo cobrado y lo pagado de los alquileres (no lo devengado).
        String galpon = (String) alquiler(post(t, base + "/alquileres", Map.of("sentido", "TOMADO", "objeto",
                "INSTALACION", "contactoId", vecino, "descripcion", "Galpón", "modalidad", "FIJO", "tarifaUsd", 150,
                "inicio", hoy.toString()))).get("id");
        String pagoGalpon = UUID.randomUUID().toString();
        post(t, "/api/alquileres/" + galpon + "/movimientos", Map.of("id", pagoGalpon, "tipo", "PAGO", "montoUsd", 150));
        var resumen = get(t, "/api/finanzas/resumen?periodo=ANIO&establecimientoId=" + finca);
        assertThat(num(resumen.get("totalAlquileresCobradosUsd"))).isEqualTo(280.0);
        assertThat(num(resumen.get("totalAlquileresPagadosUsd"))).isEqualTo(150.0);
        assertThat(num(resumen.get("balanceUsd"))).isEqualTo(130.0);
        post(t, "/api/alquileres/movimientos/" + pagoGalpon + "/anular", Map.of("motivo", "Duplicado"));
        resumen = get(t, "/api/finanzas/resumen?periodo=ANIO&establecimientoId=" + finca);
        assertThat(num(resumen.get("balanceUsd"))).isEqualTo(280.0);

        // ------------------------------------------------------------ permisos
        String email = "op+" + UUID.randomUUID() + "@x.ve";
        var invitado = post(t, "/api/usuarios", Map.of("nombre", "Operador", "email", email, "rol", "OPERADOR",
                "establecimientoIds", List.of(finca)));
        String op = (String) http.post().uri("/api/auth/login")
                .body(Map.of("email", email, "password", invitado.get("claveTemporal"))).retrieve().body(MAPA).get("token");
        // El operador lleva la bitácora pero no da de alta activos ni ve alquileres.
        a = activo(registrar(op, tractor, Map.of("tipo", "USO", "lectura", 1460)));
        assertThat(num(a.get("lecturaActual"))).isEqualTo(1460.0);
        assertThat(postFallido(op, base + "/activos", Map.of("nombre", "Otro", "tipo", "OTRO")))
                .isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(estadoGet(op, base + "/alquileres")).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat((List<?>) get(op, "/api/activos/" + tractor).get("alquileres")).isEmpty();

        // Otro cliente no ve el activo; la RLS sin tenant no devuelve filas.
        String ajeno = tokenNuevoCliente("Vecino curioso");
        assertThat(estadoGet(ajeno, "/api/activos/" + tractor)).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM activo", Integer.class)).isZero();
        assertThat(jdbcApp.queryForObject("SELECT count(*) FROM alquiler", Integer.class)).isZero();
    }
}
