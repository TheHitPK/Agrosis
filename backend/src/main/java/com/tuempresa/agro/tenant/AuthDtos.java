package com.tuempresa.agro.tenant;

import java.time.Instant;
import java.util.UUID;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public final class AuthDtos {

    private AuthDtos() {
    }

    public record LoginRequest(
            @NotBlank @Email String email,
            @NotBlank String password) {
    }

    public record RegistroRequest(
            @NotBlank @Size(max = 200) String nombreCliente,
            /** RIF venezolano: V/E/J/P/G + 8 dígitos + dígito verificador. Opcional para productores personas naturales. */
            @Pattern(regexp = "^[VEJPGvejpg]-?\\d{8}-?\\d$", message = "RIF inválido (ej. J-12345678-9)") String rif,
            @NotNull Cliente.Tipo tipo,
            @NotBlank @Size(max = 200) String nombre,
            @NotBlank @Email @Size(max = 254) String email,
            @NotBlank @Size(min = 8, max = 72, message = "La contraseña debe tener entre 8 y 72 caracteres") String password) {
    }

    public record UsuarioInfo(UUID id, String nombre, String email, Usuario.Rol rol) {
    }

    public record ClienteInfo(UUID id, String nombre) {
    }

    public record Sesion(String token, Instant expiraEn, UsuarioInfo usuario, ClienteInfo cliente) {
    }

    public record Perfil(UsuarioInfo usuario, ClienteInfo cliente) {
    }
}
