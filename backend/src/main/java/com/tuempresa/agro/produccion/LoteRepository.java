package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface LoteRepository extends JpaRepository<Lote, UUID> {

    Optional<Lote> findByIdAndClienteId(UUID id, UUID clienteId);

    List<Lote> findByClienteIdAndEstablecimientoIdOrderByFechaIngresoDesc(UUID clienteId, UUID establecimientoId);

    List<Lote> findByClienteIdAndEstablecimientoIdAndEstadoOrderByFechaIngresoDesc(
            UUID clienteId, UUID establecimientoId, Lote.Estado estado);

    @Query(value = "SELECT EXISTS (SELECT 1 FROM lote WHERE establecimiento_id = :est AND upper(codigo) = upper(:codigo))",
            nativeQuery = true)
    boolean existeCodigo(@Param("est") UUID establecimientoId, @Param("codigo") String codigo);
}
