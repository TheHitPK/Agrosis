package com.tuempresa.agro.finanzas;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

public interface ContactoRepository extends JpaRepository<Contacto, UUID> {

    List<Contacto> findByClienteIdAndActivoTrueOrderByNombre(UUID clienteId);

    Optional<Contacto> findByIdAndClienteId(UUID id, UUID clienteId);

    Optional<Contacto> findByClienteIdAndRif(UUID clienteId, String rif);
}
