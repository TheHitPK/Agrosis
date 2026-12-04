package com.tuempresa.agro.tenant;

import java.security.SecureRandom;
import java.time.OffsetDateTime;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.SesionesVigentes;

/**
 * Usuarios de la cuenta, administrados por el ADMIN. No hay correo saliente: el
 * administrador entrega la clave temporal en persona (o por mensaje) y el usuario
 * la cambia al entrar por primera vez.
 */
@Service
public class UsuarioService {

    /** Sin 0/O, 1/l/I: la clave se dicta o se copia a mano. */
    private static final String ALFABETO = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final int LARGO_CLAVE = 10;
    private static final SecureRandom AZAR = new SecureRandom();

    public record UsuarioDto(UUID id, String nombre, String email, Usuario.Rol rol, boolean activo,
                             boolean debeCambiarClave, List<UUID> establecimientoIds, OffsetDateTime creadoEn) {
    }

    public record NuevoUsuarioRequest(
            @NotBlank @Size(max = 200) String nombre,
            @NotBlank @Email @Size(max = 254) String email,
            @NotNull Usuario.Rol rol,
            List<UUID> establecimientoIds) {
    }

    public record CambioUsuarioRequest(
            @NotNull Usuario.Rol rol,
            @NotNull Boolean activo,
            List<UUID> establecimientoIds) {
    }

    /** La clave temporal se muestra una sola vez: no se guarda en claro. */
    public record ConClave(UsuarioDto usuario, String claveTemporal) {
    }

    private final UsuarioRepository usuarios;
    private final UsuarioEstablecimientoRepository asignaciones;
    private final AuthService auth;
    private final PasswordEncoder encoder;
    private final JdbcClient jdbc;
    private final SesionesVigentes sesiones;

    public UsuarioService(UsuarioRepository usuarios, UsuarioEstablecimientoRepository asignaciones, AuthService auth,
                          PasswordEncoder encoder, JdbcClient jdbc, SesionesVigentes sesiones) {
        this.usuarios = usuarios;
        this.asignaciones = asignaciones;
        this.auth = auth;
        this.encoder = encoder;
        this.jdbc = jdbc;
        this.sesiones = sesiones;
    }

    @Transactional(readOnly = true)
    public List<UsuarioDto> listar() {
        UUID clienteId = UsuarioActual.requerido().clienteId();
        Map<UUID, List<UUID>> porUsuario = asignaciones.findByClienteId(clienteId).stream()
                .collect(Collectors.groupingBy(a -> a.getId().usuarioId(),
                        Collectors.mapping(a -> a.getId().establecimientoId(), Collectors.toList())));
        return usuarios.findByClienteIdOrderByNombre(clienteId).stream()
                .map(u -> dto(u, porUsuario.getOrDefault(u.getId(), List.of())))
                .toList();
    }

    @Transactional
    public ConClave invitar(NuevoUsuarioRequest req) {
        UsuarioActual yo = UsuarioActual.requerido();
        validarRol(req.rol());
        Set<UUID> fincas = fincasValidas(yo.clienteId(), req.rol(), req.establecimientoIds());
        if (auth.emailRegistrado(req.email())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe una cuenta con ese email");
        }
        String clave = claveTemporal();
        Usuario u = new Usuario(yo.clienteId(), req.email(), req.nombre().trim(), encoder.encode(clave), req.rol());
        u.marcarClaveTemporal();
        usuarios.saveAndFlush(u);
        asignar(u, fincas);
        return new ConClave(dto(u, List.copyOf(fincas)), clave);
    }

    @Transactional
    public UsuarioDto cambiar(UUID id, CambioUsuarioRequest req) {
        UsuarioActual yo = UsuarioActual.requerido();
        Usuario u = editable(id, yo);
        validarRol(req.rol());
        Set<UUID> fincas = fincasValidas(yo.clienteId(), req.rol(), req.establecimientoIds());
        u.cambiarRol(req.rol());
        u.cambiarActivo(req.activo());
        asignaciones.borrarDeUsuario(u.getId());
        asignaciones.flush();
        asignar(u, fincas);
        olvidarAlConfirmar(u.getId());
        return dto(u, List.copyOf(fincas));
    }

    /** Clave olvidada: el administrador genera otra temporal; las sesiones abiertas del usuario se cierran. */
    @Transactional
    public ConClave restablecerClave(UUID id) {
        UsuarioActual yo = UsuarioActual.requerido();
        Usuario u = editable(id, yo);
        String clave = claveTemporal();
        u.cambiarClave(encoder.encode(clave), true);
        olvidarAlConfirmar(u.getId());
        List<UUID> fincas = asignaciones.findByUsuarioId(u.getId()).stream()
                .map(a -> a.getId().establecimientoId()).toList();
        return new ConClave(dto(u, fincas), clave);
    }

    private Usuario editable(UUID id, UsuarioActual yo) {
        Usuario u = usuarios.findByIdAndClienteId(id, yo.clienteId())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Usuario no encontrado"));
        if (u.getRol() == Usuario.Rol.ADMIN) {
            // Incluye al propio administrador: así nunca se queda la cuenta sin dueño.
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "El administrador de la cuenta no se puede modificar desde aquí");
        }
        return u;
    }

    private static void validarRol(Usuario.Rol rol) {
        if (rol == Usuario.Rol.ADMIN) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "La cuenta tiene un solo administrador. Usa el rol Gerente para alguien de confianza.");
        }
    }

    /** OPERADOR y CONSULTA necesitan al menos una finca; GERENTE ve todas, no se le asignan. */
    private Set<UUID> fincasValidas(UUID clienteId, Usuario.Rol rol, List<UUID> pedidas) {
        if (rol.veTodosLosEstablecimientos()) {
            return Set.of();
        }
        Set<UUID> ids = pedidas == null ? Set.of() : new LinkedHashSet<>(pedidas);
        if (ids.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Asigna al menos una finca");
        }
        long propias = jdbc.sql("SELECT count(*) FROM establecimiento WHERE cliente_id = ? AND id = ANY(?)")
                .param(clienteId)
                .param(ids.toArray(UUID[]::new))
                .query(Long.class)
                .single();
        if (propias != ids.size()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Alguna de las fincas no existe");
        }
        return ids;
    }

    private void asignar(Usuario u, Set<UUID> fincas) {
        for (UUID f : fincas) {
            asignaciones.save(new UsuarioEstablecimiento(u.getId(), f, u.getClienteId()));
        }
    }

    /** El caché de sesiones se borra después del commit: antes, otro request podría releer el estado viejo. */
    private void olvidarAlConfirmar(UUID usuarioId) {
        sesiones.olvidar(usuarioId);
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                sesiones.olvidar(usuarioId);
            }
        });
    }

    static String claveTemporal() {
        var sb = new StringBuilder(LARGO_CLAVE);
        for (int i = 0; i < LARGO_CLAVE; i++) {
            sb.append(ALFABETO.charAt(AZAR.nextInt(ALFABETO.length())));
        }
        return sb.toString();
    }

    private static UsuarioDto dto(Usuario u, List<UUID> fincas) {
        return new UsuarioDto(u.getId(), u.getNombre(), u.getEmail(), u.getRol(), u.isActivo(),
                u.isDebeCambiarClave(), fincas, u.getCreadoEn());
    }
}
