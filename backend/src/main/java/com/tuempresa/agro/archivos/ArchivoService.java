package com.tuempresa.agro.archivos;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.UUID;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.tenant.UsuarioActual;

@Service
public class ArchivoService {

    static final int LADO_MINIATURA = 320;
    static final int MAX_BYTES = 10 * 1024 * 1024;

    private final AlmacenArchivos almacen;
    private final ArchivoRepository archivos;
    private final AccesoEstablecimiento acceso;
    private final EntityManager em;

    public ArchivoService(AlmacenArchivos almacen, ArchivoRepository archivos, AccesoEstablecimiento acceso,
                          EntityManager em) {
        this.almacen = almacen;
        this.archivos = archivos;
        this.acceso = acceso;
        this.em = em;
    }

    /** Los bytes de un archivo, con su tipo. */
    public record Contenido(byte[] datos, String tipoContenido, String sha256) {
    }

    /**
     * Guarda una foto (JPEG o PNG) y su miniatura. Se llama dentro de la
     * transacción de quien la usa (p. ej. la foto del animal), que ya verificó el acceso.
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public Archivo guardarImagen(UsuarioActual u, UUID establecimientoId, Archivo.Proposito proposito, byte[] datos) {
        if (datos == null || datos.length == 0) {
            throw invalido("El archivo está vacío");
        }
        if (datos.length > MAX_BYTES) {
            throw new ResponseStatusException(HttpStatus.CONTENT_TOO_LARGE, "La foto supera los 10 MB");
        }
        String tipo = Imagenes.tipoContenido(datos);
        if (tipo == null) {
            throw invalido("Formato no soportado: sube una foto JPG o PNG");
        }
        byte[] mini;
        try {
            mini = Imagenes.miniatura(datos, LADO_MINIATURA);
        } catch (IllegalArgumentException e) {
            throw invalido(e.getMessage());
        }

        UUID id = UUID.randomUUID();
        String base = u.clienteId() + "/" + id;
        String clave = base + (tipo.equals("image/png") ? ".png" : ".jpg");
        String claveMini = base + "-mini.jpg";
        // Primero los bytes: si falla la BD queda un archivo huérfano (inofensivo), nunca una fila sin bytes.
        almacen.guardar(clave, datos);
        almacen.guardar(claveMini, mini);

        Archivo a = new Archivo(id, u.clienteId(), establecimientoId, proposito, tipo, datos.length,
                sha256(datos), clave, claveMini, u.id());
        em.persist(a);
        return a;
    }

    @Transactional(readOnly = true)
    public Contenido descargar(UUID archivoId, boolean miniatura) {
        Archivo a = archivos.findByIdAndClienteId(archivoId, TenantContext.clienteRequerido())
                .orElseThrow(ArchivoService::noEncontrado);
        if (a.getEstablecimientoId() != null) {
            acceso.verificarLectura(a.getEstablecimientoId());
        }
        boolean usarMini = miniatura && a.getClaveMiniatura() != null;
        byte[] datos = almacen.leer(usarMini ? a.getClaveMiniatura() : a.getClave())
                .orElseThrow(ArchivoService::noEncontrado);
        return new Contenido(datos, usarMini ? "image/jpeg" : a.getTipoContenido(),
                usarMini ? null : a.getSha256());
    }

    private static String sha256(byte[] datos) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(datos));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private static ResponseStatusException noEncontrado() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Archivo no encontrado");
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
