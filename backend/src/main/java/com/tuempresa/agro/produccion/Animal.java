package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

/**
 * Animal de manejo individual (bovinos, caprinos, ovinos, porcinos reproductores).
 *
 * <p>Los campos de identidad se fijan en el alta. Los campos de la sección
 * "proyección" NO se editan directamente: los recalcula {@link ProyeccionAnimal}
 * a partir del historial de {@link EventoAnimal}.
 */
@Entity
@Table(name = "animal")
public class Animal {

    public enum Sexo { M, H }

    public enum Origen { NACIMIENTO, COMPRA, INVENTARIO_INICIAL }

    public enum Estado { ACTIVO, VENDIDO, MUERTO }

    public enum EstadoReproductivo { VACIA, SERVIDA, PRENADA }

    // ---- Identidad ----
    /** Lo puede generar la app (alta sin señal, idempotente); si no, se genera en el alta. */
    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    /** Finca actual: la del alta o la del último TRASLADO vigente (la fija {@link ProyeccionAnimal}). */
    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Column(name = "especie_id", nullable = false, updatable = false)
    private Short especieId;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "raza_id")
    private Raza raza;

    @Column(nullable = false, length = 40)
    private String identificacion;

    @Column(length = 80)
    private String nombre;

    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(nullable = false, length = 1)
    private Sexo sexo;

    @Column(name = "fecha_nacimiento")
    private LocalDate fechaNacimiento;

    @Column(name = "madre_id")
    private UUID madreId;

    @Column(name = "padre_id")
    private UUID padreId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20, updatable = false)
    private Origen origen;

    /** Token opaco para la URL firmada de la ficha (QR). Se genera en el alta y no cambia. */
    @Column(name = "qr_token", nullable = false, updatable = false)
    private UUID qrToken;

    // ---- Proyección (derivada de eventos) ----
    @Column(name = "rodeo_id")
    private UUID rodeoId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 12)
    private Estado estado = Estado.ACTIVO;

    @Column(name = "fecha_baja")
    private Instant fechaBaja;

    @Column(name = "peso_actual_kg", precision = 7, scale = 2)
    private BigDecimal pesoActualKg;

    @Column(name = "fecha_ultimo_peso")
    private Instant fechaUltimoPeso;

    @Enumerated(EnumType.STRING)
    @Column(name = "estado_reproductivo", length = 10)
    private EstadoReproductivo estadoReproductivo;

    @Column(name = "numero_partos", nullable = false)
    private short numeroPartos;

    @Column(name = "fecha_ultimo_parto")
    private Instant fechaUltimoParto;

    @Column(nullable = false)
    private boolean destetado;

    public enum Apetito { NORMAL, BAJO, NO_COME }

    /** Último día de retiro de carne por un producto aplicado (no se puede vender antes). */
    @Column(name = "retiro_carne_hasta")
    private LocalDate retiroCarneHasta;

    @Column(name = "retiro_leche_hasta")
    private LocalDate retiroLecheHasta;

    /** Escala 1 (muy flaca) a 5 (obesa), de la última revisión. */
    @Column(name = "condicion_corporal", precision = 2, scale = 1)
    private BigDecimal condicionCorporal;

    @Enumerated(EnumType.STRING)
    @Column(length = 10)
    private Apetito apetito;

    @Column(name = "fecha_ultima_revision")
    private Instant fechaUltimaRevision;

    /** Foto actual (no es proyección: se cambia subiendo otra). */
    @Column(name = "foto_id")
    private UUID fotoId;

    protected Animal() {
    }

    /** Precio de compra o valor de inventario (no es proyección: es un dato de la entrada). */
    @Column(name = "costo_inicial_usd", precision = 12, scale = 2)
    private BigDecimal costoInicialUsd;

    public void cambiarFoto(UUID archivoId) {
        this.fotoId = archivoId;
    }

    public void fijarCostoInicial(BigDecimal usd) {
        this.costoInicialUsd = usd == null ? null : usd.setScale(2, java.math.RoundingMode.HALF_UP);
    }

    public BigDecimal getCostoInicialUsd() { return costoInicialUsd; }

    public Animal(UUID id, UUID clienteId, UUID establecimientoId, Short especieId, Raza raza, String identificacion,
                  String nombre, Sexo sexo, LocalDate fechaNacimiento, UUID madreId, UUID padreId, Origen origen) {
        this.id = id != null ? id : UUID.randomUUID();
        this.clienteId = clienteId;
        this.establecimientoId = establecimientoId;
        this.especieId = especieId;
        this.raza = raza;
        this.identificacion = identificacion;
        this.nombre = nombre;
        this.sexo = sexo;
        this.fechaNacimiento = fechaNacimiento;
        this.madreId = madreId;
        this.padreId = padreId;
        this.origen = origen;
        this.qrToken = UUID.randomUUID();
    }

    /** Usado solo por {@link ProyeccionAnimal}. */
    void aplicarProyeccion(ProyeccionAnimal.Estado p) {
        if (p.establecimientoId != null) {
            this.establecimientoId = p.establecimientoId;
        }
        this.rodeoId = p.rodeoId;
        this.estado = p.estado;
        this.fechaBaja = p.fechaBaja;
        this.pesoActualKg = p.pesoKg;
        this.fechaUltimoPeso = p.fechaPeso;
        this.estadoReproductivo = sexo == Sexo.H ? p.estadoReproductivo : null;
        this.numeroPartos = (short) p.partos;
        this.fechaUltimoParto = p.fechaUltimoParto;
        this.destetado = p.destetado;
        this.retiroCarneHasta = p.retiroCarneHasta;
        this.retiroLecheHasta = p.retiroLecheHasta;
        this.condicionCorporal = p.condicionCorporal;
        this.apetito = p.apetito;
        this.fechaUltimaRevision = p.fechaUltimaRevision;
    }

    /** ¿Tiene retiro de carne vigente en esa fecha? (No se puede vender para consumo.) */
    public boolean enRetiroCarne(LocalDate fecha) {
        return retiroCarneHasta != null && !fecha.isAfter(retiroCarneHasta);
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Short getEspecieId() { return especieId; }
    public Raza getRaza() { return raza; }
    public String getIdentificacion() { return identificacion; }
    public String getNombre() { return nombre; }
    public Sexo getSexo() { return sexo; }
    public LocalDate getFechaNacimiento() { return fechaNacimiento; }
    public UUID getMadreId() { return madreId; }
    public UUID getPadreId() { return padreId; }
    public Origen getOrigen() { return origen; }
    public UUID getQrToken() { return qrToken; }
    public UUID getRodeoId() { return rodeoId; }
    public Estado getEstado() { return estado; }
    public Instant getFechaBaja() { return fechaBaja; }
    public BigDecimal getPesoActualKg() { return pesoActualKg; }
    public Instant getFechaUltimoPeso() { return fechaUltimoPeso; }
    public EstadoReproductivo getEstadoReproductivo() { return estadoReproductivo; }
    public int getNumeroPartos() { return numeroPartos; }
    public Instant getFechaUltimoParto() { return fechaUltimoParto; }
    public boolean isDestetado() { return destetado; }
    public LocalDate getRetiroCarneHasta() { return retiroCarneHasta; }
    public LocalDate getRetiroLecheHasta() { return retiroLecheHasta; }
    public BigDecimal getCondicionCorporal() { return condicionCorporal; }
    public Apetito getApetito() { return apetito; }
    public Instant getFechaUltimaRevision() { return fechaUltimaRevision; }
    public UUID getFotoId() { return fotoId; }
}
