package com.tuempresa.agro.recursos;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface FuenteAguaRepository extends JpaRepository<FuenteAgua, UUID> {

    Optional<FuenteAgua> findByIdAndClienteId(UUID id, UUID clienteId);

    List<FuenteAgua> findByClienteIdAndEstablecimientoIdOrderByNombre(UUID clienteId, UUID establecimientoId);

    @Query(value = "SELECT EXISTS (SELECT 1 FROM fuente_agua WHERE establecimiento_id = :est "
            + "AND lower(nombre) = lower(:nombre))", nativeQuery = true)
    boolean existeNombre(UUID est, String nombre);
}
