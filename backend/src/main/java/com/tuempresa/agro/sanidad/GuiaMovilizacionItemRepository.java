package com.tuempresa.agro.sanidad;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface GuiaMovilizacionItemRepository extends JpaRepository<GuiaMovilizacionItem, Long> {

    List<GuiaMovilizacionItem> findByClienteIdAndGuiaIdIn(UUID clienteId, Collection<UUID> guiaIds);
}
