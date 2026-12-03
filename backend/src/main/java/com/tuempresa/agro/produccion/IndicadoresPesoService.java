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

    public record IndicadoresPeso(Periodo periodo, UUID rodeoId, CategoriaBovina categoria, List<PeriodoPeso> periodos) {
    }

    /** Fila cruda del agregado SQL. */
    record Fila(OffsetDateTime inicio, int pesajes, int animales, BigDecimal pesoPromedio, BigDecimal gdpPromedio,
                int conGdp) {
    }

    private final AccesoEstablecimiento acceso;
    private final JdbcClient jdbc;
    private final AnimalRepository animales;

    public IndicadoresPesoService(AccesoEstablecimiento acceso, JdbcClient jdbc, AnimalRepository animales) {
        this.acceso = acceso;
        this.jdbc = jdbc;
        this.animales = animales;
    }

    /**
     * @param categoria si se indica, solo cuentan los animales que HOY tienen esa
     *                  categoría (la categoría depende de la edad y se calcula al leer).
     */
    @Transactional(readOnly = true)
    public IndicadoresPeso calcular(UUID establecimientoId, Periodo periodo, UUID rodeoId, CategoriaBovina categoria) {
        UsuarioActual u = acceso.verificarLectura(establecimientoId);

        LocalDate hoy = LocalDate.now(AnimalService.ZONA);
        LocalDate actual = periodo.inicioDe(hoy);
        LocalDate desde = periodo.anterior(actual, periodo.cantidad - 1);
        LocalDate hasta = periodo.siguiente(actual);

        List<UUID> deLaCategoria = null;
        if (categoria != null) {
            deLaCategoria = animales.findByClienteIdAndEstablecimientoIdOrderByIdentificacion(u.clienteId(), establecimientoId)
                    .stream()
                    .filter(a -> a.getEspecieId() == Especie.BOVINO)
                    .filter(a -> CategoriaBovina.de(a.getSexo(), a.getFechaNacimiento(), a.isDestetado(),
                            a.getNumeroPartos(), hoy) == categoria)
                    .map(Animal::getId)
                    .toList();
            if (deLaCategoria.isEmpty()) {
                return new IndicadoresPeso(periodo, rodeoId, categoria, serie(periodo, desde, hasta, Map.of()));
            }
        }

        String filtros = (rodeoId == null ? ""
                : " AND e.animal_id IN (SELECT a.id FROM animal a WHERE a.cliente_id = :cliente AND a.rodeo_id = :rodeo)")
                + (deLaCategoria == null ? "" : " AND e.animal_id IN (:animales)");

        // La RLS ya filtra por cliente; el filtro explícito es la segunda capa.
        String sql = """
                WITH validos AS (
                    SELECT e.animal_id, e.fecha, e.peso_kg, e.tipo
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
                -- El peso al nacer sirve de punto de partida para la GDP del becerro,
                -- pero no entra en los conteos ni en el peso promedio (lo distorsiona).
                SELECT time_bucket(CAST(:intervalo AS interval), g.fecha, 'America/Caracas') AS inicio,
                       count(*) FILTER (WHERE g.tipo <> 'NACIMIENTO')                    AS pesajes,
                       count(DISTINCT g.animal_id) FILTER (WHERE g.tipo <> 'NACIMIENTO') AS animales,
                       avg(g.peso_kg) FILTER (WHERE g.tipo <> 'NACIMIENTO')              AS peso_promedio,
                       avg(g.gdp)                                                        AS gdp_promedio,
                       count(g.gdp)                                                      AS con_gdp
                FROM con_gdp g
                WHERE g.fecha >= :desde AND g.fecha < :hasta
                GROUP BY 1
                HAVING count(*) FILTER (WHERE g.tipo <> 'NACIMIENTO') > 0
                ORDER BY 1
                """.formatted(filtros);

        var consulta = jdbc.sql(sql)
                .param("cliente", u.clienteId())
                .param("establecimiento", establecimientoId)
                .param("intervalo", periodo.intervalo)
                .param("desde", desde.atStartOfDay(AnimalService.ZONA).toOffsetDateTime())
                .param("hasta", hasta.atStartOfDay(AnimalService.ZONA).toOffsetDateTime());
        if (rodeoId != null) {
            consulta = consulta.param("rodeo", rodeoId);
        }
        if (deLaCategoria != null) {
            consulta = consulta.param("animales", deLaCategoria);
        }
        Map<LocalDate, Fila> porInicio = new HashMap<>();
        for (Fila f : consulta.query(Fila.class).list()) {
            porInicio.put(f.inicio().atZoneSameInstant(AnimalService.ZONA).toLocalDate(), f);
        }
        return new IndicadoresPeso(periodo, rodeoId, categoria, serie(periodo, desde, hasta, porInicio));
    }

    /** Serie continua: los periodos sin pesajes también aparecen, vacíos. */
    private static List<PeriodoPeso> serie(Periodo periodo, LocalDate desde, LocalDate hasta,
                                           Map<LocalDate, Fila> porInicio) {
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
        return periodos;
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
