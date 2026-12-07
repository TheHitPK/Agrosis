package com.tuempresa.agro.sanidad;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface GuiaMovilizacionRepository extends JpaRepository<GuiaMovilizacion, UUID> {

    Optional<GuiaMovilizacion> findByIdAndClienteId(UUID id, UUID clienteId);

    List<GuiaMovilizacion> findByClienteIdAndEstablecimientoIdOrderByEmitidaDescCreadoEnDesc(UUID clienteId,
                                                                                             UUID establecimientoId);

    @Query("""
            SELECT count(g) > 0 FROM GuiaMovilizacion g
            WHERE g.clienteId = :clienteId AND upper(g.numero) = upper(:numero) AND g.anulada = false""")
    boolean existeNumero(UUID clienteId, String numero);
}
