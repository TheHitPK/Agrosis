package com.tuempresa.agro.tenant;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface UsuarioRepository extends JpaRepository<Usuario, UUID> {

    /** Filtro de aplicación además de la RLS: siempre acotar por cliente. */
    Optional<Usuario> findByIdAndClienteId(UUID id, UUID clienteId);

    List<Usuario> findByClienteIdOrderByNombre(UUID clienteId);
}
