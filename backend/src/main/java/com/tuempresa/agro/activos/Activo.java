package com.tuempresa.agro.activos;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Maquinaria, vehículo, bomba, planta eléctrica... con su medidor y plan de servicio. */
@Entity
@Table(name = "activo")
public class Activo {

    public enum Tipo {
        TRACTOR, IMPLEMENTO, VEHICULO, MOTO, BOMBA, PLANTA_ELECTRICA, ORDENADORA, EQUIPO, INSTALACION, OTRO
    }

    /** Horómetro, odómetro o ninguno. */
    public enum Medidor { HORAS, KM, NINGUNO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    /** Finca actual: cambia con un traslado (queda en la bitácora). */
    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Column(nullable = false, length = 80)
    private String nombre;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private Tipo tipo;

    private String marca;
    private String modelo;
    private String serial;
    private Short anio;

    @Column(name = "fecha_adquisicion")
    private LocalDate fechaAdquisicion;

    @Column(name = "valor_usd")
    private BigDecimal valorUsd;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 7)
    private Medidor medidor = Medidor.NINGUNO;

    @Column(name = "lectura_inicial", nullable = false)
    private BigDecimal lecturaInicial = BigDecimal.ZERO;

    @Column(name = "servicio_cada")
    private BigDecimal servicioCada;

    @Column(name = "servicio_cada_dias")
    private Short servicioCadaDias;

    @Column(nullable = false)
    private boolean activo = true;

    private String observacion;

    /** Depreciación lineal: sin vida útil (o sin valor) no se calcula. */
    @Column(name = "vida_util_anios")
    private Short vidaUtilAnios;

    @Column(name = "valor_residual_usd")
    private BigDecimal valorResidualUsd;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    protected Activo() {
    }

    public Activo(UUID id, UUID clienteId, UUID establecimientoId) {
        this.id = id;
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
    }

    void actualizar(String nombre, Tipo tipo, String marca, String modelo, String serial, Short anio,
                    LocalDate fechaAdquisicion, BigDecimal valorUsd, Medidor medidor, BigDecimal lecturaInicial,
                    BigDecimal servicioCada, Short servicioCadaDias, String observacion, Short vidaUtilAnios,
                    BigDecimal valorResidualUsd) {
        this.vidaUtilAnios = vidaUtilAnios;
        this.valorResidualUsd = valorResidualUsd;
        this.nombre = nombre;
        this.tipo = tipo;
        this.marca = marca;
        this.modelo = modelo;
        this.serial = serial;
        this.anio = anio;
        this.fechaAdquisicion = fechaAdquisicion;
        this.valorUsd = valorUsd;
        this.medidor = medidor;
        this.lecturaInicial = lecturaInicial;
        this.servicioCada = servicioCada;
        this.servicioCadaDias = servicioCadaDias;
        this.observacion = observacion;
    }

    void trasladar(UUID establecimientoId) {
        this.establecimientoId = establecimientoId;
    }

    void setActivo(boolean activo) {
        this.activo = activo;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public String getNombre() { return nombre; }
    public Tipo getTipo() { return tipo; }
    public String getMarca() { return marca; }
    public String getModelo() { return modelo; }
    public String getSerial() { return serial; }
    public Short getAnio() { return anio; }
    public LocalDate getFechaAdquisicion() { return fechaAdquisicion; }
    public BigDecimal getValorUsd() { return valorUsd; }
    public Medidor getMedidor() { return medidor; }
    public BigDecimal getLecturaInicial() { return lecturaInicial; }
    public BigDecimal getServicioCada() { return servicioCada; }
    public Short getServicioCadaDias() { return servicioCadaDias; }
    public boolean isActivo() { return activo; }
    public String getObservacion() { return observacion; }
    public Instant getCreadoEn() { return creadoEn; }
    public Short getVidaUtilAnios() { return vidaUtilAnios; }
    public BigDecimal getValorResidualUsd() { return valorResidualUsd; }
}
