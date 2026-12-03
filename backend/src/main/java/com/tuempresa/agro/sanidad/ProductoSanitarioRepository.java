package com.tuempresa.agro.sanidad;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface ProductoSanitarioRepository extends JpaRepository<ProductoSanitario, UUID> {

    List<ProductoSanitario> findByClienteIdAndActivoTrueOrderByNombre(UUID clienteId);

    Optional<ProductoSanitario> findByIdAndClienteId(UUID id, UUID clienteId);

    boolean existsByClienteIdAndNombreIgnoreCase(UUID clienteId, String nombre);
}
