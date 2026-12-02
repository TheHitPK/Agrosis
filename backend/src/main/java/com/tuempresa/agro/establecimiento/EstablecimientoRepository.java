package com.tuempresa.agro.establecimiento;

import java.util.List;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface EstablecimientoRepository extends JpaRepository<Establecimiento, UUID> {

    @EntityGraph(attributePaths = "tipoBioma")
    List<Establecimiento> findByClienteIdOrderByNombre(UUID clienteId);

    boolean existsByIdAndClienteId(UUID id, UUID clienteId);

    /** Solo los asignados al usuario (roles OPERADOR / CONSULTA). */
    @EntityGraph(attributePaths = "tipoBioma")
    @Query("""
            select e from Establecimiento e
            where e.clienteId = :clienteId
              and e.id in (select ue.id.establecimientoId from UsuarioEstablecimiento ue
                           where ue.id.usuarioId = :usuarioId)
            order by e.nombre
            """)
    List<Establecimiento> findAsignados(@Param("clienteId") UUID clienteId, @Param("usuarioId") UUID usuarioId);
}
