package com.tuempresa.agro.tenant;

import org.springframework.data.jpa.repository.JpaRepository;

public interface UsuarioEstablecimientoRepository
        extends JpaRepository<UsuarioEstablecimiento, UsuarioEstablecimiento.Id> {
}
