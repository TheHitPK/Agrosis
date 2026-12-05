package com.tuempresa.agro.activos;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface ActivoRepository extends JpaRepository<Activo, UUID> {

    Optional<Activo> findByIdAndClienteId(UUID id, UUID clienteId);

    List<Activo> findByClienteIdAndEstablecimientoId(UUID clienteId, UUID establecimientoId);

    @Query("SELECT count(a) > 0 FROM Activo a WHERE a.establecimientoId = :est AND lower(a.nombre) = lower(:nombre) "
            + "AND a.id <> :excepto")
    boolean existeNombre(UUID est, String nombre, UUID excepto);
}
