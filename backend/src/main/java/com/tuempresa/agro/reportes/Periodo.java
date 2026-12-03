package com.tuempresa.agro.reportes;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.List;

/**
 * Agrupación temporal común a los reportes (índices de peso, finanzas).
 * Las semanas empiezan el lunes, como {@code time_bucket('1 week')} de TimescaleDB.
 */
public enum Periodo {
    SEMANA("1 week", 12), MES("1 month", 12), ANIO("1 year", 5);

    public static final ZoneId ZONA = ZoneId.of("America/Caracas");

    /** Intervalo para {@code time_bucket}. */
    public final String intervalo;

    /** Cuántos periodos muestra un reporte por defecto. */
    public final int cantidad;

    Periodo(String intervalo, int cantidad) {
        this.intervalo = intervalo;
        this.cantidad = cantidad;
    }

    public LocalDate inicioDe(LocalDate d) {
        return switch (this) {
            case SEMANA -> d.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
            case MES -> d.withDayOfMonth(1);
            case ANIO -> d.withDayOfYear(1);
        };
    }

    public LocalDate siguiente(LocalDate inicio) {
        return switch (this) {
            case SEMANA -> inicio.plusWeeks(1);
            case MES -> inicio.plusMonths(1);
            case ANIO -> inicio.plusYears(1);
        };
    }

    public LocalDate anterior(LocalDate inicio, int n) {
        return switch (this) {
            case SEMANA -> inicio.minusWeeks(n);
            case MES -> inicio.minusMonths(n);
            case ANIO -> inicio.minusYears(n);
        };
    }

    /** Rango por defecto [desde, hasta) que termina en el periodo en curso. */
    public Rango rangoHasta(LocalDate hoy) {
        LocalDate actual = inicioDe(hoy);
        return new Rango(anterior(actual, cantidad - 1), siguiente(actual));
    }

    /** Inicios de todos los periodos del rango, en orden. */
    public List<LocalDate> inicios(Rango r) {
        List<LocalDate> lista = new ArrayList<>();
        for (LocalDate d = r.desde(); d.isBefore(r.hasta()); d = siguiente(d)) {
            lista.add(d);
        }
        return lista;
    }

    public record Rango(LocalDate desde, LocalDate hasta) {
    }
}
