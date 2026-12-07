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

import com.tuempresa.agro.config.SesionesVigentes;
import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.tenant.AuthDtos.CambioClaveRequest;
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
                      String rol, String passwordHash, boolean activo, int versionSesion,
                      boolean debeCambiarClave) {
    }

    private final JdbcClient jdbc;
    private final EntityManager em;
    private final UsuarioRepository usuarios;
    private final ClienteRepository clientes;
    private final PasswordEncoder encoder;
    private final TokenService tokens;
    private final TransactionTemplate tx;
    private final SesionesVigentes sesiones;
    /** Para igualar el tiempo de respuesta cuando el email no existe. */
    private final String hashFicticio;

    public AuthService(JdbcClient jdbc, EntityManager em, UsuarioRepository usuarios, ClienteRepository clientes,
                       PasswordEncoder encoder, TokenService tokens, PlatformTransactionManager txManager,
                       SesionesVigentes sesiones) {
        this.sesiones = sesiones;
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
        ClienteInfo cliente = TenantContext.ejecutarComo(c.clienteId(), () -> tx.execute(status ->
                ClienteInfo.de(clientes.findById(c.clienteId()).orElseThrow())));
        return sesion(c.id(), c.clienteId(), rol, c.versionSesion(),
                new UsuarioInfo(c.id(), c.nombre(), c.email(), rol, c.debeCambiarClave()), cliente);
    }

    /** Alta self-service: crea el cliente (tenant) y su usuario ADMIN en una sola transacción. */
    public Sesion registrar(RegistroRequest req) {
        if (buscarCredencial(req.email()).isPresent()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe una cuenta con ese email");
        }
        UUID clienteId = UUID.randomUUID();
        String rif = Rif.normalizar(req.rif());

        Usuario admin = TenantContext.ejecutarComo(clienteId, () -> tx.execute(status -> {
            em.persist(new Cliente(clienteId, req.nombreCliente().trim(), rif, req.tipo()));
            return usuarios.save(new Usuario(clienteId, req.email(), req.nombre().trim(),
                    encoder.encode(req.password()), Usuario.Rol.ADMIN));
        }));

        return sesion(admin.getId(), clienteId, admin.getRol(), admin.getVersionSesion(),
                info(admin),
                new ClienteInfo(clienteId, req.nombreCliente().trim(), false));
    }

    @Transactional(readOnly = true)
    public Perfil perfil(UUID usuarioId) {
        UUID clienteId = TenantContext.clienteRequerido();
        Usuario u = usuarios.findByIdAndClienteId(usuarioId, clienteId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
        Cliente c = clientes.findById(clienteId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
        return new Perfil(info(u), ClienteInfo.de(c));
    }

    /** Ajustes de la cuenta (solo ADMIN, lo controla el controlador). Devuelve el perfil actualizado. */
    @Transactional
    public Perfil cambiarAjustes(UUID usuarioId, AuthDtos.AjustesCuenta r) {
        Cliente c = clientes.findById(TenantContext.clienteRequerido())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
        c.setExigirGuiaVenta(r.exigirGuiaVenta());
        return perfil(usuarioId);
    }

    /**
     * El usuario cambia su propia clave. Las demás sesiones (otros teléfonos) se cierran;
     * esta sigue con el token nuevo que se devuelve.
     */
    public Sesion cambiarClave(UUID usuarioId, CambioClaveRequest req) {
        UUID clienteId = TenantContext.clienteRequerido();
        if (req.nueva().equals(req.actual())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "La contraseña nueva debe ser distinta de la actual");
        }
        Sesion s = tx.execute(status -> {
            Usuario u = usuarios.findByIdAndClienteId(usuarioId, clienteId)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED));
            if (!encoder.matches(req.actual(), u.getPasswordHash())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "La contraseña actual no es correcta");
            }
            u.cambiarClave(encoder.encode(req.nueva()), false);
            usuarios.flush();
            Cliente c = clientes.findById(clienteId).orElseThrow();
            return sesion(u.getId(), clienteId, u.getRol(), u.getVersionSesion(), info(u),
                    ClienteInfo.de(c));
        });
        sesiones.olvidar(usuarioId);
        return s;
    }

    static UsuarioInfo info(Usuario u) {
        return new UsuarioInfo(u.getId(), u.getNombre(), u.getEmail(), u.getRol(), u.isDebeCambiarClave());
    }

    /** ¿Hay una cuenta con ese email en cualquier cliente? (el email es único global). */
    boolean emailRegistrado(String email) {
        return buscarCredencial(email).isPresent();
    }

    private Optional<Credencial> buscarCredencial(String email) {
        return jdbc.sql("SELECT * FROM auth_buscar_usuario(?)")
                .param(email.trim())
                .query(Credencial.class)
                .optional();
    }

    private Sesion sesion(UUID usuarioId, UUID clienteId, Usuario.Rol rol, int version, UsuarioInfo u, ClienteInfo c) {
        TokenService.TokenEmitido t = tokens.emitir(usuarioId, clienteId, rol, version);
        return new Sesion(t.valor(), t.expiraEn(), u, c);
    }
}
