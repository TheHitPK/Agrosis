package com.tuempresa.agro.activos;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface MovimientoAlquilerRepository extends JpaRepository<MovimientoAlquiler, UUID> {

    Optional<MovimientoAlquiler> findByIdAndClienteId(UUID id, UUID clienteId);

    List<MovimientoAlquiler> findByClienteIdAndAlquilerIdOrderByFechaDescRegistradoEnDesc(UUID clienteId, UUID alquilerId);

    @Query("SELECT m FROM MovimientoAlquiler m WHERE m.clienteId = :cliente AND m.alquilerId IN :alquileres "
            + "AND m.anulado = false")
    List<MovimientoAlquiler> vigentesDe(UUID cliente, Collection<UUID> alquileres);
}
