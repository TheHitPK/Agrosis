package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface ComprobanteRepository extends JpaRepository<Comprobante, UUID> {

    @EntityGraph(attributePaths = {"contacto", "items"})
    Optional<Comprobante> findByIdAndClienteId(UUID id, UUID clienteId);

    /** Todas las compras del cliente en el rango [desde, hasta). */
    @EntityGraph(attributePaths = {"contacto", "items"})
    @Query("""
            select distinct c from Comprobante c
            where c.clienteId = :clienteId and c.tipo = com.tuempresa.agro.finanzas.Comprobante.Tipo.COMPRA
              and c.fecha >= :desde and c.fecha < :hasta
            order by c.fecha desc, c.creadoEn desc
            """)
    List<Comprobante> compras(@Param("clienteId") UUID clienteId, @Param("desde") LocalDate desde,
                              @Param("hasta") LocalDate hasta);

    /** Compras imputadas a un establecimiento en el rango [desde, hasta). */
    @EntityGraph(attributePaths = {"contacto", "items"})
    @Query("""
            select distinct c from Comprobante c
            where c.clienteId = :clienteId and c.tipo = com.tuempresa.agro.finanzas.Comprobante.Tipo.COMPRA
              and c.fecha >= :desde and c.fecha < :hasta and c.establecimientoId = :establecimientoId
            order by c.fecha desc, c.creadoEn desc
            """)
    List<Comprobante> comprasDe(@Param("clienteId") UUID clienteId, @Param("desde") LocalDate desde,
                                @Param("hasta") LocalDate hasta, @Param("establecimientoId") UUID establecimientoId);

    @Query("""
            select count(c) > 0 from Comprobante c
            where c.clienteId = :clienteId and c.tipo = :tipo and c.contacto.id = :contactoId
              and upper(c.numeroDocumento) = upper(:numero)
              and c.estado = com.tuempresa.agro.finanzas.Comprobante.Estado.REGISTRADO
            """)
    boolean existeDocumento(@Param("clienteId") UUID clienteId, @Param("tipo") Comprobante.Tipo tipo,
                            @Param("contactoId") UUID contactoId, @Param("numero") String numero);

    /** Última tasa BCV usada, para proponerla en el formulario. */
    @Query("""
            select c.tasaBcv from Comprobante c
            where c.clienteId = :clienteId and c.tasaBcv is not null
            order by c.fecha desc, c.creadoEn desc
            limit 1
            """)
    Optional<BigDecimal> ultimaTasa(@Param("clienteId") UUID clienteId);
}
