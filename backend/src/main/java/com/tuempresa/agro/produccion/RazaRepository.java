package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface RazaRepository extends JpaRepository<Raza, Integer> {

    /** Razas del catálogo global + las propias del cliente. */
    @Query("""
            select r from Raza r
            where r.especieId = :especieId and (r.clienteId is null or r.clienteId = :clienteId)
            order by r.nombre
            """)
    List<Raza> visibles(@Param("especieId") Short especieId, @Param("clienteId") UUID clienteId);
}
