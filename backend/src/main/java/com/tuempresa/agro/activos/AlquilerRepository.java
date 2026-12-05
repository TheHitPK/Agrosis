package com.tuempresa.agro.activos;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface AlquilerRepository extends JpaRepository<Alquiler, UUID> {

    Optional<Alquiler> findByIdAndClienteId(UUID id, UUID clienteId);

    List<Alquiler> findByClienteIdAndEstablecimientoIdOrderByInicioDesc(UUID clienteId, UUID establecimientoId);
}
