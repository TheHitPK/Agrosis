package com.tuempresa.agro.activos;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface RegistroActivoRepository extends JpaRepository<RegistroActivo, UUID> {

    Optional<RegistroActivo> findByIdAndClienteId(UUID id, UUID clienteId);

    List<RegistroActivo> findByClienteIdAndActivoIdOrderByFechaDescRegistradoEnDesc(UUID clienteId, UUID activoId);

    @Query("SELECT r FROM RegistroActivo r WHERE r.clienteId = :cliente AND r.activoId IN :activos")
    List<RegistroActivo> deActivos(UUID cliente, Collection<UUID> activos);
}
