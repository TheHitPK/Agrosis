package com.tuempresa.agro.tenant;

import java.util.Optional;
import java.util.UUID;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.tenant.AuthDtos.ClienteInfo;
import com.tuempresa.agro.tenant.AuthDtos.LoginRequest;
import com.tuempresa.agro.tenant.AuthDtos.Perfil;
import com.tuempresa.agro.tenant.AuthDtos.RegistroRequest;
import com.tuempresa.agro.tenant.AuthDtos.Sesion;
import com.tuempresa.agro.tenant.AuthDtos.UsuarioInfo;

@Service
public class AuthService {

    /** Fila devuelta por la función SECURITY DEFINER auth_buscar_usuario(email). */
    record Credencial(UUID id, UUID clienteId, String clienteNombre, String email, String nombre,
                      String rol, String passwordHash, boolean activo) {
    }

    private final JdbcClient jdbc;
    private final EntityManager em;
    private final UsuarioRepository usuarios;
    private final ClienteRepository clientes;
    private final PasswordEncoder encoder;
    private final TokenService tokens;
    private final TransactionTemplate tx;
    /** Para igualar el tiempo de respuesta cuando el email no existe. */
    private final String hashFicticio;

    public AuthService(JdbcClient jdbc, EntityManager em, UsuarioRepository usuarios, ClienteRepository clientes,
                       PasswordEncoder encoder, TokenService tokens, PlatformTransactionManager txManager) {
        this.jdbc = jdbc;
        this.em = em;
        this.usuarios = usuarios;
        this.clientes = clientes;
        this.encoder = encoder;
        this.tokens = tokens;
        this.tx = new TransactionTemplate(txManager);
        this.hashFicticio = encoder.encode("contraseña-ficticia-para-tiempo-constante");
    }

    public Sesion login(LoginRequest req) {
        Optional<Credencial> cred = buscarCredencial(req.email());
        boolean ok = encoder.matches(req.password(), cred.map(Credencial::passwordHash).orElse(hashFicticio));
        if (cred.isEmpty() || !ok || !cred.get().activo()) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Email o contraseña incorrectos");
        }
        Credencial c = cred.get();
        Usuario.Rol rol = Usuario.Rol.valueOf(c.rol());
        return sesion(c.id(), c.clienteId(), rol,
                new UsuarioInfo(c.id(), c.nombre(), c.email(), rol),
                new ClienteInfo(c.clienteId(), c.clienteNombre()));
    }

    /** Alta self-service: crea el cliente (tenant) y su usuario ADMIN en una sola transacción. */
    public Sesion registrar(RegistroRequest req) {
        if (buscarCredencial(req.email()).isPresent()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe una cuenta con ese email");
        }
        UUID clienteId = UUID.randomUUID();
        String rif = normalizarRif(req.rif());

        Usuario admin = TenantContext.ejecutarComo(clienteId, () -> tx.execute(status -> {
            em.persist(new Cliente(clienteId, req.nombreCliente().trim(), rif, req.tipo()));
            return usuarios.save(new Usuario(clienteId, req.email(), req.nombre().trim(),
                    encoder.encode(req.password()), Usuario.Rol.ADMIN));
        }));

        return sesion(admin.getId(), clienteId, admin.getRol(),
                new UsuarioInfo(admin.getId(), admin.getNombre(), admin.getEmail(), admin.getRol()),
                new ClienteInfo(clienteId, req.nombreCliente().trim()));
    }

    @Transactional(readOnly = true)
    public Perfil perfil(UUID usuarioId) {
        UUID clienteId = TenantContext.clienteRequerido();
        Usuario u = usuarios.findByIdAndClienteId(usuarioId, clienteId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
        Cliente c = clientes.findById(clienteId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
        return new Perfil(new UsuarioInfo(u.getId(), u.getNombre(), u.getEmail(), u.getRol()),
                new ClienteInfo(c.getId(), c.getNombre()));
    }

    private Optional<Credencial> buscarCredencial(String email) {
        return jdbc.sql("SELECT * FROM auth_buscar_usuario(?)")
                .param(email.trim())
                .query(Credencial.class)
                .optional();
    }

    private Sesion sesion(UUID usuarioId, UUID clienteId, Usuario.Rol rol, UsuarioInfo u, ClienteInfo c) {
        TokenService.TokenEmitido t = tokens.emitir(usuarioId, clienteId, rol);
        return new Sesion(t.valor(), t.expiraEn(), u, c);
    }

    /** "j123456789" -> "J-12345678-9". */
    static String normalizarRif(String rif) {
        if (rif == null || rif.isBlank()) {
            return null;
        }
        String s = rif.replace("-", "").toUpperCase();
        return s.charAt(0) + "-" + s.substring(1, 9) + "-" + s.charAt(9);
    }
}
