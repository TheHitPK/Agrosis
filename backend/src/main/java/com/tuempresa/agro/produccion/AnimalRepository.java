package com.tuempresa.agro.produccion;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface AnimalRepository extends JpaRepository<Animal, UUID> {

    @EntityGraph(attributePaths = "raza")
    List<Animal> findByClienteIdAndEstablecimientoIdAndEstadoOrderByIdentificacion(
            UUID clienteId, UUID establecimientoId, Animal.Estado estado);

    @EntityGraph(attributePaths = "raza")
    List<Animal> findByClienteIdAndEstablecimientoIdOrderByIdentificacion(UUID clienteId, UUID establecimientoId);

    @EntityGraph(attributePaths = "raza")
    Optional<Animal> findByIdAndClienteId(UUID id, UUID clienteId);

    @Query("""
            select count(a) > 0 from Animal a
            where a.establecimientoId = :establecimientoId and a.especieId = :especieId
              and upper(a.identificacion) = upper(:identificacion)
            """)
    boolean existeIdentificacion(@Param("establecimientoId") UUID establecimientoId,
                                 @Param("especieId") Short especieId,
                                 @Param("identificacion") String identificacion);

    List<Animal> findByClienteIdAndMadreIdOrderByFechaNacimientoDesc(UUID clienteId, UUID madreId);

    List<Animal> findByClienteIdAndPadreIdOrderByFechaNacimientoDesc(UUID clienteId, UUID padreId);

    /** Activos del establecimiento, opcionalmente de un rodeo (para aplicaciones masivas). */
    List<Animal> findByClienteIdAndEstablecimientoIdAndRodeoIdAndEstado(
            UUID clienteId, UUID establecimientoId, UUID rodeoId, Animal.Estado estado);

    @EntityGraph(attributePaths = "raza")
    Optional<Animal> findByClienteIdAndQrToken(UUID clienteId, UUID qrToken);

    List<Animal> findByClienteIdAndIdIn(UUID clienteId, java.util.Collection<UUID> ids);
}
