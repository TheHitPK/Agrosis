package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.UUID;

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
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;

/** Línea de un comprobante. Inmutable (la BD no permite UPDATE/DELETE). */
@Entity
@Immutable
@Table(name = "item_comprobante")
public class ItemComprobante {

    private static final BigDecimal CIEN = BigDecimal.valueOf(100);

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "comprobante_id", nullable = false)
    private Comprobante comprobante;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(nullable = false)
    private short linea;

    @Column(nullable = false, length = 200)
    private String descripcion;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private CategoriaGasto categoria;

    @Column(nullable = false, precision = 12, scale = 3)
    private BigDecimal cantidad;

    @Column(name = "precio_unitario", nullable = false, precision = 14, scale = 2)
    private BigDecimal precioUnitario;

    @Column(name = "alicuota_iva", nullable = false, precision = 4, scale = 2)
    private BigDecimal alicuotaIva;

    @Column(nullable = false, precision = 14, scale = 2)
    private BigDecimal monto;

    @Column(name = "monto_usd", nullable = false, precision = 14, scale = 2)
    private BigDecimal montoUsd;

    @Column(name = "rodeo_id")
    private UUID rodeoId;

    @Column(name = "animal_id")
    private UUID animalId;

    @Column(name = "lote_id")
    private UUID loteId;

    @Column(name = "activo_id")
    private UUID activoId;

    @Column(name = "es_igtf", nullable = false)
    private boolean esIgtf;

    protected ItemComprobante() {
    }

    /**
     * Calcula monto = cantidad × precio × (1 + IVA/100) y su equivalente en USD
     * (si la moneda es VES, dividiendo por la tasa BCV del comprobante).
     */
    ItemComprobante(Comprobante c, int linea, String descripcion, CategoriaGasto categoria, BigDecimal cantidad,
                    BigDecimal precioUnitario, BigDecimal alicuotaIva, Destino destino, UUID destinoId,
                    boolean esIgtf) {
        if (destino != null) {
            switch (destino) {
                case RODEO -> this.rodeoId = destinoId;
                case ANIMAL -> this.animalId = destinoId;
                case LOTE -> this.loteId = destinoId;
                case ACTIVO -> this.activoId = destinoId;
            }
        }
        this.esIgtf = esIgtf;
        this.comprobante = c;
        this.clienteId = c.getClienteId();
        this.linea = (short) linea;
        this.descripcion = descripcion;
        this.categoria = categoria;
        this.cantidad = cantidad.setScale(3, RoundingMode.HALF_UP);
        this.precioUnitario = precioUnitario.setScale(2, RoundingMode.HALF_UP);
        this.alicuotaIva = alicuotaIva.setScale(2, RoundingMode.HALF_UP);
        BigDecimal factorIva = BigDecimal.ONE.add(alicuotaIva.divide(CIEN, 4, RoundingMode.HALF_UP));
        this.monto = cantidad.multiply(precioUnitario).multiply(factorIva).setScale(2, RoundingMode.HALF_UP);
        this.montoUsd = c.getMoneda() == Comprobante.Moneda.USD
                ? monto
                : monto.divide(c.getTasaBcv(), 2, RoundingMode.HALF_UP);
    }

    public UUID getId() { return id; }
    public int getLinea() { return linea; }
    public String getDescripcion() { return descripcion; }
    public CategoriaGasto getCategoria() { return categoria; }
    public BigDecimal getCantidad() { return cantidad; }
    public BigDecimal getPrecioUnitario() { return precioUnitario; }
    public BigDecimal getAlicuotaIva() { return alicuotaIva; }
    public BigDecimal getMonto() { return monto; }
    public BigDecimal getMontoUsd() { return montoUsd; }
    public boolean isEsIgtf() { return esIgtf; }

    /** A qué está imputada la línea (null = a la finca). */
    public Destino getDestino() {
        return rodeoId != null ? Destino.RODEO : animalId != null ? Destino.ANIMAL
                : loteId != null ? Destino.LOTE : activoId != null ? Destino.ACTIVO : null;
    }

    public UUID getDestinoId() {
        return rodeoId != null ? rodeoId : animalId != null ? animalId : loteId != null ? loteId : activoId;
    }
}
