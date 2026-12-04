package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

/** Peso estimado con una foto. Inmutable: queda como registro para calibrar las siguientes. */
@Entity
@Immutable
@Table(name = "estimacion_peso")
public class EstimacionPeso {

    @Id
    private UUID id;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(name = "establecimiento_id", nullable = false)
    private UUID establecimientoId;

    @Column(name = "animal_id", nullable = false)
    private UUID animalId;

    @Column(name = "archivo_id", nullable = false)
    private UUID archivoId;

    @Column(name = "creado_en", nullable = false)
    private Instant creadoEn;

    @Column(name = "creado_por")
    private UUID creadoPor;

    @Column(name = "largo_cm", nullable = false, precision = 6, scale = 1)
    private BigDecimal largoCm;

    @Column(name = "profundidad_cm", nullable = false, precision = 6, scale = 1)
    private BigDecimal profundidadCm;

    @Column(name = "perimetro_cm", nullable = false, precision = 6, scale = 1)
    private BigDecimal perimetroCm;

    @Column(name = "alto_cm", precision = 6, scale = 1)
    private BigDecimal altoCm;

    @Column(name = "peso_formula_kg", nullable = false, precision = 7, scale = 2)
    private BigDecimal pesoFormulaKg;

    @Column(name = "peso_kg", nullable = false, precision = 7, scale = 2)
    private BigDecimal pesoKg;

    @Column(name = "peso_min_kg", nullable = false, precision = 7, scale = 2)
    private BigDecimal pesoMinKg;

    @Column(name = "peso_max_kg", nullable = false, precision = 7, scale = 2)
    private BigDecimal pesoMaxKg;

    @Column(name = "pares_calibracion", nullable = false)
    private int paresCalibracion;

    @Column(nullable = false, length = 60)
    private String modelo;

    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false, columnDefinition = "jsonb")
    private List<String> avisos = new ArrayList<>();

    protected EstimacionPeso() {
    }

    EstimacionPeso(Animal animal, UUID archivoId, UUID usuarioId, BigDecimal largoCm, BigDecimal profundidadCm,
                   BigDecimal perimetroCm, BigDecimal altoCm, BigDecimal pesoFormulaKg,
                   CalibracionPeso.Resultado calibrado, String modelo, List<String> avisos) {
        this.id = UUID.randomUUID();
        this.clienteId = animal.getClienteId();
        this.establecimientoId = animal.getEstablecimientoId();
        this.animalId = animal.getId();
        this.archivoId = archivoId;
        this.creadoEn = Instant.now();
        this.creadoPor = usuarioId;
        this.largoCm = escala(largoCm, 1);
        this.profundidadCm = escala(profundidadCm, 1);
        this.perimetroCm = escala(perimetroCm, 1);
        this.altoCm = altoCm == null ? null : escala(altoCm, 1);
        this.pesoFormulaKg = escala(pesoFormulaKg, 2);
        this.pesoKg = kg(calibrado.pesoKg());
        this.pesoMinKg = kg(calibrado.minKg());
        this.pesoMaxKg = kg(calibrado.maxKg());
        this.paresCalibracion = calibrado.pares();
        this.modelo = modelo;
        this.avisos = avisos == null ? new ArrayList<>() : new ArrayList<>(avisos);
    }

    private static BigDecimal escala(BigDecimal v, int s) {
        return v.setScale(s, RoundingMode.HALF_UP);
    }

    /** Pesos redondeados al kilo: más decimales serían precisión falsa. */
    private static BigDecimal kg(double v) {
        return BigDecimal.valueOf(Math.round(v)).setScale(2, RoundingMode.UNNECESSARY);
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public UUID getAnimalId() { return animalId; }
    public UUID getArchivoId() { return archivoId; }
    public Instant getCreadoEn() { return creadoEn; }
    public BigDecimal getLargoCm() { return largoCm; }
    public BigDecimal getProfundidadCm() { return profundidadCm; }
    public BigDecimal getPerimetroCm() { return perimetroCm; }
    public BigDecimal getAltoCm() { return altoCm; }
    public BigDecimal getPesoFormulaKg() { return pesoFormulaKg; }
    public BigDecimal getPesoKg() { return pesoKg; }
    public BigDecimal getPesoMinKg() { return pesoMinKg; }
    public BigDecimal getPesoMaxKg() { return pesoMaxKg; }
    public int getParesCalibracion() { return paresCalibracion; }
    public String getModelo() { return modelo; }
    public List<String> getAvisos() { return avisos; }
}
