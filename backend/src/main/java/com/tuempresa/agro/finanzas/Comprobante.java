package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.CascadeType;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.OneToMany;
import jakarta.persistence.OrderBy;
import jakarta.persistence.Table;

/**
 * Comprobante con líneas. En la 5a solo se usan COMPRA (gastos); VENTA queda
 * para la emisión fiscal de la 5b. No se borra: se anula con motivo.
 */
@Entity
@Table(name = "comprobante")
public class Comprobante {

    public enum Tipo { COMPRA, VENTA }

    public enum Moneda { USD, VES }

    public enum Estado { REGISTRADO, ANULADO }

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false, updatable = false)
    private UUID clienteId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10, updatable = false)
    private Tipo tipo;

    /** Null = gasto general de la empresa (no imputado a una finca). */
    @Column(name = "establecimiento_id", updatable = false)
    private UUID establecimientoId;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "contacto_id", updatable = false)
    private Contacto contacto;

    @Column(nullable = false, updatable = false)
    private LocalDate fecha;

    @Column(name = "numero_documento", length = 30, updatable = false)
    private String numeroDocumento;

    @Column(name = "numero_control", length = 30, updatable = false)
    private String numeroControl;

    @Enumerated(EnumType.STRING)
    @org.hibernate.annotations.JdbcTypeCode(org.hibernate.type.SqlTypes.CHAR)
    @Column(nullable = false, length = 3, updatable = false)
    private Moneda moneda;

    @Column(name = "tasa_bcv", precision = 14, scale = 4, updatable = false)
    private BigDecimal tasaBcv;

    @Column(nullable = false, precision = 14, scale = 2, updatable = false)
    private BigDecimal total;

    @Column(name = "total_usd", nullable = false, precision = 14, scale = 2, updatable = false)
    private BigDecimal totalUsd;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 10)
    private Estado estado = Estado.REGISTRADO;

    @Column(name = "motivo_anulacion", columnDefinition = "text")
    private String motivoAnulacion;

    @Column(columnDefinition = "text", updatable = false)
    private String observacion;

    @Column(name = "usuario_id", updatable = false)
    private UUID usuarioId;

    @Column(name = "creado_en", nullable = false, insertable = false, updatable = false)
    private Instant creadoEn;

    /** Monto pagado en divisas sobre el que se calculó el IGTF (null = sin IGTF). */
    @Column(name = "base_igtf", precision = 14, scale = 2, updatable = false)
    private BigDecimal baseIgtf;

    /** Foto o PDF de la factura. */
    @Column(name = "factura_id")
    private UUID facturaId;

    @OneToMany(mappedBy = "comprobante", cascade = CascadeType.PERSIST, orphanRemoval = false)
    @OrderBy("linea")
    private List<ItemComprobante> items = new ArrayList<>();

    protected Comprobante() {
    }

    public Comprobante(UUID clienteId, Tipo tipo, UUID establecimientoId, Contacto contacto, LocalDate fecha,
                       String numeroDocumento, String numeroControl, Moneda moneda, BigDecimal tasaBcv,
                       String observacion, UUID usuarioId) {
        this.clienteId = clienteId;
        this.tipo = tipo;
        this.establecimientoId = establecimientoId;
        this.contacto = contacto;
        this.fecha = fecha;
        this.numeroDocumento = numeroDocumento;
        this.numeroControl = numeroControl;
        this.moneda = moneda;
        this.tasaBcv = tasaBcv;
        this.observacion = observacion;
        this.usuarioId = usuarioId;
        this.total = BigDecimal.ZERO;
        this.totalUsd = BigDecimal.ZERO;
    }

    /** Agrega una línea y actualiza los totales. Solo antes de persistir. */
    void agregar(ItemComprobante item) {
        items.add(item);
        total = total.add(item.getMonto());
        totalUsd = totalUsd.add(item.getMontoUsd());
    }

    void anular(String motivo) {
        this.estado = Estado.ANULADO;
        this.motivoAnulacion = motivo;
    }

    /** Solo antes de persistir. */
    void fijarBaseIgtf(BigDecimal base) {
        this.baseIgtf = base;
    }

    void adjuntarFactura(UUID archivoId) {
        this.facturaId = archivoId;
    }

    public BigDecimal getBaseIgtf() { return baseIgtf; }
    public UUID getFacturaId() { return facturaId; }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public Tipo getTipo() { return tipo; }
    public UUID getEstablecimientoId() { return establecimientoId; }
    public Contacto getContacto() { return contacto; }
    public LocalDate getFecha() { return fecha; }
    public String getNumeroDocumento() { return numeroDocumento; }
    public String getNumeroControl() { return numeroControl; }
    public Moneda getMoneda() { return moneda; }
    public BigDecimal getTasaBcv() { return tasaBcv; }
    public BigDecimal getTotal() { return total; }
    public BigDecimal getTotalUsd() { return totalUsd; }
    public Estado getEstado() { return estado; }
    public String getMotivoAnulacion() { return motivoAnulacion; }
    public String getObservacion() { return observacion; }
    public Instant getCreadoEn() { return creadoEn; }
    public List<ItemComprobante> getItems() { return items; }
}
