package com.tuempresa.agro.produccion;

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

/**
 * Lote o parvada: porcinos de levante/engorde, aves y patos. Los datos de alta
 * son fijos; el resto (cantidad, peso, alimento, huevos, estado) es proyección
 * de {@link EventoLote} y solo lo escribe {@link ProyeccionLote}.
 */
@Entity
@Table(name = "lote")
public class Lote {

    public enum Proposito {
        ENGORDE, LEVANTE, POSTURA,
        /** Gallos y gallinas (o patos) que dan huevo fértil para incubar. */
        REPRODUCTORAS,
        /** Criollas de patio: doble propósito (huevos, crías y venta), con gallos. */
        PATIO;

        /** Recoge huevos. */
        public boolean ponedor() {
            return this == POSTURA || this == REPRODUCTORAS || this == PATIO;
        }

        /** Lleva machos (gallos) y da huevo fértil. */
        public boolean conGallos() {
            return this == REPRODUCTORAS || this == PATIO;
        }
    }

    public enum Estado { ACTIVO, CERRADO }

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    /** Finca actual: proyección (la del ingreso o la del último traslado). */
    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Column(name = "especie_id", nullable = false, updatable = false)
    private Short especieId;

    @Column(name = "raza_id")
    private Integer razaId;

    @Column(nullable = false, length = 40)
    private String codigo;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 15)
    private Proposito proposito;

    /** Ubicación actual: proyección (la del alta o la del último traslado). */
    @Column(length = 80)
    private String ubicacion;

    @Column(name = "ubicacion_alta", length = 80, updatable = false)
    private String ubicacionAlta;

    @Column(name = "fecha_ingreso", nullable = false)
    private Instant fechaIngreso;

    @Column(name = "edad_ingreso_dias", nullable = false)
    private short edadIngresoDias;

    @Column(name = "creado_en", nullable = false, updatable = false)
    private Instant creadoEn = Instant.now();

    // ---- Proyección ----
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private Estado estado = Estado.ACTIVO;

    @Column(name = "fecha_cierre")
    private Instant fechaCierre;

    @Column(name = "cantidad_inicial", nullable = false)
    private int cantidadInicial;

    @Column(name = "cantidad_actual", nullable = false)
    private int cantidadActual;

    @Column(nullable = false)
    private int muertes;

    @Column(nullable = false)
    private int descartes;

    @Column(nullable = false)
    private int vendidos;

    @Column(name = "peso_promedio_kg", precision = 9, scale = 3)
    private BigDecimal pesoPromedioKg;

    @Column(name = "fecha_ultimo_peso")
    private Instant fechaUltimoPeso;

    @Column(name = "alimento_kg", nullable = false, precision = 12, scale = 2)
    private BigDecimal alimentoKg = BigDecimal.ZERO;

    @Column(nullable = false)
    private long huevos;

    @Column(name = "retiro_carne_hasta")
    private LocalDate retiroCarneHasta;

    @Column(name = "retiro_huevo_hasta")
    private LocalDate retiroHuevoHasta;

    protected Lote() {
    }

    public Lote(UUID id, UUID clienteId, UUID establecimientoId, Short especieId, Integer razaId, String codigo,
                Proposito proposito, String ubicacion, Instant fechaIngreso, int edadIngresoDias) {
        this.id = id != null ? id : UUID.randomUUID();
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.especieId = especieId;
        this.razaId = razaId;
        this.codigo = codigo;
        this.proposito = proposito;
        this.ubicacion = ubicacion;
        this.ubicacionAlta = ubicacion;
        this.fechaIngreso = fechaIngreso;
        this.edadIngresoDias = (short) edadIngresoDias;
    }

    /** Solo la usa {@link ProyeccionLote}. */
    void proyectar(ProyeccionLote.Estado p) {
        this.cantidadInicial = p.inicial();
        this.cantidadActual = p.actual();
        this.muertes = p.muertes();
        this.descartes = p.descartes();
        this.vendidos = p.vendidos();
        this.pesoPromedioKg = p.pesoPromedioKg();
        this.fechaUltimoPeso = p.fechaUltimoPeso();
        this.alimentoKg = p.alimentoKg();
        this.huevos = p.huevos();
        this.retiroCarneHasta = p.retiroCarneHasta();
        this.retiroHuevoHasta = p.retiroHuevoHasta();
        this.estado = p.cerradoEn() != null ? Estado.CERRADO : Estado.ACTIVO;
        this.fechaCierre = p.cerradoEn();
        if (p.establecimientoId() != null) {
            this.establecimientoId = p.establecimientoId();
        }
        this.ubicacion = p.trasladado() ? p.ubicacion() : ubicacionAlta;
    }

    public boolean enRetiroCarne(LocalDate dia) {
        return retiroCarneHasta != null && !dia.isAfter(retiroCarneHasta);
    }

    public boolean enRetiroHuevo(LocalDate dia) {
        return retiroHuevoHasta != null && !dia.isAfter(retiroHuevoHasta);
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Short getEspecieId() { return especieId; }
    public Integer getRazaId() { return razaId; }
    public String getCodigo() { return codigo; }
    public Proposito getProposito() { return proposito; }
    public String getUbicacion() { return ubicacion; }
    public Instant getFechaIngreso() { return fechaIngreso; }
    public int getEdadIngresoDias() { return edadIngresoDias; }
    public Estado getEstado() { return estado; }
    public Instant getFechaCierre() { return fechaCierre; }
    public int getCantidadInicial() { return cantidadInicial; }
    public int getCantidadActual() { return cantidadActual; }
    public int getMuertes() { return muertes; }
    public int getDescartes() { return descartes; }
    public int getVendidos() { return vendidos; }
    public BigDecimal getPesoPromedioKg() { return pesoPromedioKg; }
    public Instant getFechaUltimoPeso() { return fechaUltimoPeso; }
    public BigDecimal getAlimentoKg() { return alimentoKg; }
    public long getHuevos() { return huevos; }
    public LocalDate getRetiroCarneHasta() { return retiroCarneHasta; }
    public LocalDate getRetiroHuevoHasta() { return retiroHuevoHasta; }
}
