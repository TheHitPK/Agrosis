package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Índices de pesaje del hato por semana, mes o año, con la variación contra el
 * periodo anterior. Se calculan sobre la hypertable evento_animal con
 * {@code time_bucket} de TimescaleDB (zona America/Caracas).
 *
 * <p>La ganancia diaria (GDP) de cada pesaje se mide contra el pesaje anterior
 * del mismo animal, aunque ese pesaje caiga fuera del rango consultado.
 * Los pesajes anulados no cuentan.
 */
@Service
public class IndicadoresPesoService {

    public enum Periodo {
        SEMANA("1 week", 12), MES("1 month", 12), ANIO("1 year", 5);

        final String intervalo;
        final int cantidad;

        Periodo(String intervalo, int cantidad) {
            this.intervalo = intervalo;
            this.cantidad = cantidad;
        }

        LocalDate inicioDe(LocalDate d) {
            return switch (this) {
                case SEMANA -> d.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
                case MES -> d.withDayOfMonth(1);
                case ANIO -> d.withDayOfYear(1);
            };
        }

        LocalDate siguiente(LocalDate inicio) {
            return switch (this) {
                case SEMANA -> inicio.plusWeeks(1);
                case MES -> inicio.plusMonths(1);
                case ANIO -> inicio.plusYears(1);
            };
        }

        LocalDate anterior(LocalDate inicio, int n) {
            return switch (this) {
                case SEMANA -> inicio.minusWeeks(n);
                case MES -> inicio.minusMonths(n);
                case ANIO -> inicio.minusYears(n);
            };
        }
    }

    public record PeriodoPeso(
            LocalDate inicio,
            int pesajes,
            int animales,
            BigDecimal pesoPromedioKg,
            /** Promedio de la GDP de los pesajes del periodo (kg/día). */
            BigDecimal gdpPromedioKgDia,
            /** Pesajes que tenían uno anterior y por lo tanto aportan GDP. */
            int pesajesConGdp,
            /** GDP de este periodo menos la del periodo anterior (kg/día). Null si falta alguno. */
            BigDecimal variacionGdpKgDia,
            /** Cambio porcentual del peso promedio contra el periodo anterior. */
            BigDecimal variacionPesoPct) {
    }

    public record IndicadoresPeso(Periodo periodo, UUID rodeoId, List<PeriodoPeso> periodos) {
    }

    /** Fila cruda del agregado SQL. */
    record Fila(OffsetDateTime inicio, int pesajes, int animales, BigDecimal pesoPromedio, BigDecimal gdpPromedio,
                int conGdp) {
    }

    private final AccesoEstablecimiento acceso;
    private final JdbcClient jdbc;

    public IndicadoresPesoService(AccesoEstablecimiento acceso, JdbcClient jdbc) {
        this.acceso = acceso;
        this.jdbc = jdbc;
    }

    @Transactional(readOnly = true)
    public IndicadoresPeso calcular(UUID establecimientoId, Periodo periodo, UUID rodeoId) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);

        LocalDate actual = periodo.inicioDe(LocalDate.now(AnimalService.ZONA));
        LocalDate desde = periodo.anterior(actual, periodo.cantidad - 1);
        LocalDate hasta = periodo.siguiente(actual);

        String filtroRodeo = rodeoId == null ? ""
                : " AND e.animal_id IN (SELECT a.id FROM animal a WHERE a.cliente_id = :cliente AND a.rodeo_id = :rodeo)";

        // La RLS ya filtra por cliente; el filtro explícito es la segunda capa.
        String sql = """
                WITH validos AS (
                    SELECT e.animal_id, e.fecha, e.peso_kg
                    FROM evento_animal e
                    WHERE e.cliente_id = :cliente
                      AND e.establecimiento_id = :establecimiento
                      AND e.peso_kg IS NOT NULL
                      AND e.tipo <> 'ANULACION'
                      AND NOT EXISTS (
                          SELECT 1 FROM evento_animal an
                          WHERE an.cliente_id = e.cliente_id AND an.animal_id = e.animal_id
                            AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
                      %s
                ),
                con_previo AS (
                    SELECT v.*,
                           lag(v.peso_kg) OVER w AS peso_previo,
                           lag(v.fecha)   OVER w AS fecha_previa
                    FROM validos v
                    WINDOW w AS (PARTITION BY v.animal_id ORDER BY v.fecha)
                ),
                con_gdp AS (
                    SELECT c.*,
                           CASE WHEN c.fecha_previa IS NOT NULL AND c.fecha - c.fecha_previa >= interval '1 day'
                                THEN (c.peso_kg - c.peso_previo)
                                     / (extract(epoch FROM c.fecha - c.fecha_previa) / 86400.0)
                           END AS gdp
                    FROM con_previo c
                )
                SELECT time_bucket(CAST(:intervalo AS interval), g.fecha, 'America/Caracas') AS inicio,
                       count(*)                    AS pesajes,
                       count(DISTINCT g.animal_id) AS animales,
                       avg(g.peso_kg)              AS peso_promedio,
                       avg(g.gdp)                  AS gdp_promedio,
                       count(g.gdp)                AS con_gdp
                FROM con_gdp g
                WHERE g.fecha >= :desde AND g.fecha < :hasta
                GROUP BY 1
                ORDER BY 1
                """.formatted(filtroRodeo);

        var consulta = jdbc.sql(sql)
                .param("cliente", u.clienteId())
                .param("establecimiento", establecimientoId)
                .param("intervalo", periodo.intervalo)
                .param("desde", desde.atStartOfDay(AnimalService.ZONA).toOffsetDateTime())
                .param("hasta", hasta.atStartOfDay(AnimalService.ZONA).toOffsetDateTime());
        if (rodeoId != null) {
            consulta = consulta.param("rodeo", rodeoId);
        }
        Map<LocalDate, Fila> porInicio = new HashMap<>();
        for (Fila f : consulta.query(Fila.class).list()) {
            porInicio.put(f.inicio().atZoneSameInstant(AnimalService.ZONA).toLocalDate(), f);
        }

        // Serie continua (los periodos sin pesajes también aparecen, vacíos).
        List<PeriodoPeso> periodos = new ArrayList<>();
        Fila previa = null;
        for (LocalDate inicio = desde; inicio.isBefore(hasta); inicio = periodo.siguiente(inicio)) {
            Fila f = porInicio.get(inicio);
            periodos.add(f == null
                    ? new PeriodoPeso(inicio, 0, 0, null, null, 0, null, null)
                    : new PeriodoPeso(inicio, f.pesajes(), f.animales(), escala(f.pesoPromedio(), 1),
                            escala(f.gdpPromedio(), 3), f.conGdp(),
                            diferencia(f.gdpPromedio(), previa == null ? null : previa.gdpPromedio()),
                            porcentaje(f.pesoPromedio(), previa == null ? null : previa.pesoPromedio())));
            previa = f;
        }
        return new IndicadoresPeso(periodo, rodeoId, periodos);
    }

    private static BigDecimal escala(BigDecimal v, int decimales) {
        return v == null ? null : v.setScale(decimales, RoundingMode.HALF_UP);
    }

    private static BigDecimal diferencia(BigDecimal actual, BigDecimal anterior) {
        return actual == null || anterior == null ? null : actual.subtract(anterior).setScale(3, RoundingMode.HALF_UP);
    }

    private static BigDecimal porcentaje(BigDecimal actual, BigDecimal anterior) {
        if (actual == null || anterior == null || anterior.signum() == 0) {
            return null;
        }
        return actual.subtract(anterior).multiply(BigDecimal.valueOf(100))
                .divide(anterior, 1, RoundingMode.HALF_UP);
    }
}
