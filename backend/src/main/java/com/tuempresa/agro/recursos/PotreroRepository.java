package com.tuempresa.agro.recursos;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface PotreroRepository extends JpaRepository<Potrero, UUID> {

    Optional<Potrero> findByIdAndClienteId(UUID id, UUID clienteId);

    List<Potrero> findByClienteIdAndEstablecimientoIdOrderByNombre(UUID clienteId, UUID establecimientoId);

    @Query(value = "SELECT EXISTS (SELECT 1 FROM potrero WHERE establecimiento_id = :est "
            + "AND lower(nombre) = lower(:nombre) AND id <> :excepto)", nativeQuery = true)
    boolean existeNombre(UUID est, String nombre, UUID excepto);
}
