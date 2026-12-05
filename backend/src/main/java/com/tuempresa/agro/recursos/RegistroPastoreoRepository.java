package com.tuempresa.agro.recursos;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface RegistroPastoreoRepository extends JpaRepository<RegistroPastoreo, UUID> {

    Optional<RegistroPastoreo> findByIdAndClienteId(UUID id, UUID clienteId);

    /** Estadías vigentes (rodeos en potrero ahora mismo) de la finca. */
    @Query("SELECT r FROM RegistroPastoreo r WHERE r.clienteId = :cliente AND r.establecimientoId = :est "
            + "AND r.salida IS NULL AND r.anulado = false")
    List<RegistroPastoreo> abiertos(UUID cliente, UUID est);

    @Query("SELECT r FROM RegistroPastoreo r WHERE r.clienteId = :cliente AND r.rodeoId = :rodeo "
            + "AND r.salida IS NULL AND r.anulado = false")
    Optional<RegistroPastoreo> abiertoDelRodeo(UUID cliente, UUID rodeo);

    /** Último momento registrado del rodeo (entrada o salida): no se aceptan movimientos anteriores. */
    @Query("SELECT max(coalesce(r.salida, r.entrada)) FROM RegistroPastoreo r "
            + "WHERE r.clienteId = :cliente AND r.rodeoId = :rodeo AND r.anulado = false")
    Instant ultimoMovimiento(UUID cliente, UUID rodeo);

    /** La estadía que se cerró justo cuando empezó otra (para reabrirla si esa se anula). */
    @Query("SELECT r FROM RegistroPastoreo r WHERE r.clienteId = :cliente AND r.rodeoId = :rodeo "
            + "AND r.salida = :salida AND r.anulado = false")
    List<RegistroPastoreo> cerradosEn(UUID cliente, UUID rodeo, Instant salida);

    /** Última salida de cada potrero de la finca: [potreroId, salida]. */
    @Query("SELECT r.potreroId, max(r.salida) FROM RegistroPastoreo r WHERE r.clienteId = :cliente "
            + "AND r.establecimientoId = :est AND r.anulado = false AND r.salida IS NOT NULL GROUP BY r.potreroId")
    List<Object[]> ultimasSalidas(UUID cliente, UUID est);

    List<RegistroPastoreo> findByClienteIdAndPotreroIdOrderByEntradaDesc(UUID clienteId, UUID potreroId);
}
