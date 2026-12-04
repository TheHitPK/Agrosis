package com.tuempresa.agro.produccion;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.archivos.Archivo;
import com.tuempresa.agro.archivos.ArchivoService;
import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.ia.EstimadorPesoFoto;
import com.tuempresa.agro.ia.EstimadorPesoFoto.MedicionFoto;
import com.tuempresa.agro.tenant.UsuarioActual;

/**
 * Peso estimado con una foto de lado. Guarda la foto y la estimación; NO
 * registra el pesaje: eso lo decide el usuario (puede corregir el número) con
 * un evento PESADA que lleva {@code datos.estimacionId}.
 *
 * <p>La calibración usa los pesajes de báscula hechos hasta {@value #DIAS_PAR}
 * días antes o después de cada foto anterior del mismo cliente.
 */
@Service
public class PesoFotoService {

    static final int DIAS_PAR = 3;

    /** Pares (peso por fórmula, peso de báscula más cercano en ±3 días), las 500 fotos más recientes. */
    private static final String SQL_PARES = """
            SELECT e.peso_formula_kg AS formula, p.peso_kg AS real
            FROM estimacion_peso e
            JOIN LATERAL (
                SELECT ev.peso_kg
                FROM evento_animal ev
                WHERE ev.cliente_id = e.cliente_id AND ev.animal_id = e.animal_id
                  AND ev.tipo IN ('PESADA', 'INGRESO') AND ev.peso_kg IS NOT NULL
                  AND COALESCE(ev.datos ->> 'metodo', 'BASCULA') = 'BASCULA'
                  AND ev.fecha BETWEEN e.creado_en - make_interval(days => :dias)
                                   AND e.creado_en + make_interval(days => :dias)
                  AND NOT EXISTS (
                      SELECT 1 FROM evento_animal x
                      WHERE x.cliente_id = ev.cliente_id AND x.animal_id = ev.animal_id
                        AND x.tipo = 'ANULACION' AND x.datos ->> 'eventoId' = ev.id::text)
                ORDER BY abs(extract(epoch FROM ev.fecha - e.creado_en))
                LIMIT 1
            ) p ON true
            WHERE e.cliente_id = :cliente
            ORDER BY e.creado_en DESC
            LIMIT 500
            """;

    public record EstimacionDto(UUID id, UUID animalId, UUID archivoId, Instant fecha, BigDecimal pesoKg,
                                BigDecimal pesoMinKg, BigDecimal pesoMaxKg, BigDecimal pesoFormulaKg,
                                BigDecimal largoCm, BigDecimal profundidadCm, BigDecimal perimetroCm,
                                BigDecimal altoCm, int paresCalibracion, List<String> avisos, String vistaPrevia) {
    }

    private final AnimalRepository animales;
    private final AccesoEstablecimiento acceso;
    private final ArchivoService archivos;
    private final EstimadorPesoFoto estimador;
    private final JdbcClient jdbc;
    private final EntityManager em;

    public PesoFotoService(AnimalRepository animales, AccesoEstablecimiento acceso, ArchivoService archivos,
                           EstimadorPesoFoto estimador, JdbcClient jdbc, EntityManager em) {
        this.animales = animales;
        this.acceso = acceso;
        this.archivos = archivos;
        this.estimador = estimador;
        this.jdbc = jdbc;
        this.em = em;
    }

    @Transactional
    public EstimacionDto estimar(UUID animalId, byte[] foto, String nombreArchivo) {
        Animal a = animales.findByIdAndClienteId(animalId, TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Animal no encontrado"));
        UsuarioActual u = acceso.verificarEscritura(a.getEstablecimientoId());
        if (a.getEspecieId() != Especie.BOVINO) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "El peso por foto es solo para bovinos por ahora");
        }
        if (a.getEstado() != Animal.Estado.ACTIVO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El animal ya fue dado de baja");
        }

        // Primero se valida y guarda la foto (JPG/PNG, 10 MB); si el servicio falla, la transacción se deshace.
        Archivo archivo = archivos.guardarImagen(u, a.getEstablecimientoId(), Archivo.Proposito.FOTO_PESO, foto);
        MedicionFoto m = estimador.medir(foto, nombreArchivo);
        if (m == null || m.pesoKg() == null || m.pesoKg().signum() <= 0) {
            throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, "No se pudo medir el animal en la foto");
        }

        List<CalibracionPeso.Par> pares = jdbc.sql(SQL_PARES)
                .param("dias", DIAS_PAR)
                .param("cliente", u.clienteId())
                .query((rs, i) -> new CalibracionPeso.Par(rs.getDouble("formula"), rs.getDouble("real")))
                .list();
        CalibracionPeso.Resultado cal = CalibracionPeso.aplicar(m.pesoKg().doubleValue(), pares);

        EstimacionPeso e = new EstimacionPeso(a, archivo.getId(), u.id(), m.largoCm(), m.profundidadCm(),
                m.perimetroCm(), m.altoCm(), m.pesoKg(), cal, m.modelo() == null ? "?" : m.modelo(), m.avisos());
        em.persist(e);
        return new EstimacionDto(e.getId(), a.getId(), archivo.getId(), e.getCreadoEn(), e.getPesoKg(),
                e.getPesoMinKg(), e.getPesoMaxKg(), e.getPesoFormulaKg(), e.getLargoCm(), e.getProfundidadCm(),
                e.getPerimetroCm(), e.getAltoCm(), e.getParesCalibracion(), e.getAvisos(), m.vistaPrevia());
    }
}
