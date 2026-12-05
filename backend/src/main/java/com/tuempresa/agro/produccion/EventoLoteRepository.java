package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface EventoLoteRepository extends JpaRepository<EventoLote, EventoLote.Pk> {

    List<EventoLote> findByClienteIdAndLoteIdOrderByFechaDescRegistradoEnDesc(UUID clienteId, UUID loteId);

    /** Idempotencia offline: el id del evento lo genera la app. */
    Optional<EventoLote> findFirstByClienteIdAndId(UUID clienteId, UUID id);
}
