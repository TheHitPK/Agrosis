package com.tuempresa.agro.recursos;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.locationtech.jts.geom.Point;

/** Pozo, jagüey, laguna, río... con su estado actual (operativa, baja, seca, dañada). */
@Entity
@Table(name = "fuente_agua")
public class FuenteAgua {

    public enum Tipo { POZO, JAGUEY, LAGUNA, RIO, QUEBRADA, MANANTIAL, TANQUE, BEBEDERO }

    public enum Estado { OPERATIVA, BAJA, SECA, DANADA }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false, updatable = false)
    private UUID establecimientoId;

    @Column(name = "potrero_id")
    private UUID potreroId;

    @Column(nullable = false, length = 80)
    private String nombre;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 12)
    private Tipo tipo;

    @Column(columnDefinition = "geometry(Point,4326)")
    private Point ubicacion;

    @Column(name = "capacidad_litros")
    private Integer capacidadLitros;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private Estado estado = Estado.OPERATIVA;

    @Column(name = "estado_desde", nullable = false)
    private Instant estadoDesde = Instant.now();

    private String observacion;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    protected FuenteAgua() {
    }

    public FuenteAgua(UUID id, UUID clienteId, UUID establecimientoId, UUID potreroId, String nombre, Tipo tipo,
                      Point ubicacion, Integer capacidadLitros, String observacion) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.potreroId = potreroId;
        this.nombre = nombre;
        this.tipo = tipo;
        this.ubicacion = ubicacion;
        this.capacidadLitros = capacidadLitros;
        this.observacion = observacion;
    }

    /** Devuelve true si el estado cambió (y hay que dejarlo en el historial). */
    boolean cambiarEstado(Estado nuevo, Instant desde, String observacion) {
        boolean cambio = nuevo != estado;
        if (cambio) {
            estado = nuevo;
            estadoDesde = desde;
        }
        if (observacion != null) {
            this.observacion = observacion;
        }
        return cambio;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public UUID getPotreroId() { return potreroId; }
    public String getNombre() { return nombre; }
    public Tipo getTipo() { return tipo; }
    public Point getUbicacion() { return ubicacion; }
    public Integer getCapacidadLitros() { return capacidadLitros; }
    public Estado getEstado() { return estado; }
    public Instant getEstadoDesde() { return estadoDesde; }
    public String getObservacion() { return observacion; }
}
