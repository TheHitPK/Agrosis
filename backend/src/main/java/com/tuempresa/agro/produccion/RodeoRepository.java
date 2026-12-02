package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface RodeoRepository extends JpaRepository<Rodeo, UUID> {

    List<Rodeo> findByClienteIdAndEstablecimientoIdOrderByNombre(UUID clienteId, UUID establecimientoId);

    Optional<Rodeo> findByIdAndClienteId(UUID id, UUID clienteId);
}
