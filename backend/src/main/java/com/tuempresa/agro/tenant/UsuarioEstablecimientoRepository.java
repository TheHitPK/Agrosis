package com.tuempresa.agro.tenant;

import java.util.List;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface UsuarioEstablecimientoRepository
        extends JpaRepository<UsuarioEstablecimiento, UsuarioEstablecimiento.Id> {

    List<UsuarioEstablecimiento> findByClienteId(UUID clienteId);

    @Query("select ue from UsuarioEstablecimiento ue where ue.id.usuarioId = :usuarioId")
    List<UsuarioEstablecimiento> findByUsuarioId(@Param("usuarioId") UUID usuarioId);

    @Modifying
    @Query("delete from UsuarioEstablecimiento ue where ue.id.usuarioId = :usuarioId")
    void borrarDeUsuario(@Param("usuarioId") UUID usuarioId);
}
