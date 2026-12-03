package com.tuempresa.agro.archivos;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface ArchivoRepository extends JpaRepository<Archivo, UUID> {

    Optional<Archivo> findByIdAndClienteId(UUID id, UUID clienteId);
}
