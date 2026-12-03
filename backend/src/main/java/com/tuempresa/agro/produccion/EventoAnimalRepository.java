package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface EventoAnimalRepository extends JpaRepository<EventoAnimal, EventoAnimal.Pk> {

    List<EventoAnimal> findByClienteIdAndAnimalIdOrderByFechaDescRegistradoEnDesc(UUID clienteId, UUID animalId);

    /** Idempotencia de la sincronización offline: el id del evento lo genera el cliente. */
    Optional<EventoAnimal> findFirstByClienteIdAndId(UUID clienteId, UUID id);

    /** Servicios vigentes (no anulados) hechos por un toro. */
    @Query(value = """
            SELECT count(*) FROM evento_animal e
            WHERE e.cliente_id = :clienteId AND e.tipo = 'SERVICIO' AND e.datos ->> 'toroId' = :toroId
              AND NOT EXISTS (
                  SELECT 1 FROM evento_animal an
                  WHERE an.cliente_id = e.cliente_id AND an.animal_id = e.animal_id
                    AND an.tipo = 'ANULACION' AND an.datos ->> 'eventoId' = e.id::text)
            """, nativeQuery = true)
    long contarServiciosComoToro(@Param("clienteId") UUID clienteId, @Param("toroId") String toroId);
}
