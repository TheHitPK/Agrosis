package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface EventoAnimalRepository extends JpaRepository<EventoAnimal, EventoAnimal.Pk> {

    List<EventoAnimal> findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(UUID clienteId, UUID animalId);

    /** Idempotencia de la sincronización offline: el id del evento lo genera el cliente. */
    Optional<EventoAnimal> findFirstByClienteIdAndId(UUID clienteId, UUID id);
}
