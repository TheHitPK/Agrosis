package com.tuempresa.agro.tenant;

import java.time.OffsetDateTime;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "usuario")
public class Usuario {

    public enum Rol {
        /** Dueño de la cuenta: todo, incluida la gestión de usuarios. */
        ADMIN,
        /** Ve y opera todos los establecimientos del cliente. */
        GERENTE,
        /** Opera solo los establecimientos asignados. */
        OPERADOR,
        /** Solo lectura sobre los establecimientos asignados. */
        CONSULTA;

        public boolean veTodosLosEstablecimientos() {
            return this == ADMIN || this == GERENTE;
        }
    }

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "cliente_id", nullable = false)
    private UUID clienteId;

    @Column(nullable = false, length = 254)
    private String email;

    @Column(nullable = false, length = 200)
    private String nombre;

    @Column(name = "password_hash", nullable = false)
    private String passwordHash;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Rol rol;

    @Column(nullable = false)
    private boolean activo = true;

    @Column(name = "creado_en", nullable = false, insertable = false, updatable = false)
    private OffsetDateTime creadoEn;

    protected Usuario() {
    }

    public Usuario(UUID clienteId, String email, String nombre, String passwordHash, Rol rol) {
        this.clienteId = clienteId;
        this.email = email.trim().toLowerCase();
        this.nombre = nombre;
        this.passwordHash = passwordHash;
        this.rol = rol;
    }

    public UUID getId() { return id; }
    public UUID getClienteId() { return clienteId; }
    public String getEmail() { return email; }
    public String getNombre() { return nombre; }
    public Rol getRol() { return rol; }
    public boolean isActivo() { return activo; }
}
