package com.tuempresa.agro.tenant;

import java.io.Serializable;
import java.time.OffsetDateTime;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;
import jakarta.persistence.EmbeddedId;
import jakarta.persistence.Entity;
import jakarta.persistence.Table;

/** Asignación de un usuario (OPERADOR/CONSULTA) a un establecimiento. */
@Entity
@Table(name = "usuario_establecimiento")
public class UsuarioEstablecimiento {

    @Embeddable
    public record Id(
            @Column(name = "usuario_id") UUID usuarioId,
            @Column(name = "establecimiento_id") UUID establecimientoId) implements Serializable {
    }

    @EmbeddedId
    private Id id;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(name = "asignado_en", nullable = false, insertable = false, updatable = false)
    private OffsetDateTime asignadoEn;

    protected UsuarioEstablecimiento() {
    }

    public UsuarioEstablecimiento(UUID usuarioId, UUID establecimientoId, UUID clienteId) {
        this.id = new Id(usuarioId, establecimientoId);
        this.clienteId = clienteId;
    }

    public Id getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public OffsetDateTime getAsignadoEn() { return asignadoEn; }
}
