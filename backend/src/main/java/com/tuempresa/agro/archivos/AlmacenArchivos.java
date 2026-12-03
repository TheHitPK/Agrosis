package com.tuempresa.agro.archivos;

import java.util.Optional;

/**
 * Dónde viven los bytes de los archivos. En v1 es el disco del servidor
 * ({@link AlmacenLocal}); cuando haga falta, otra implementación (S3, R2, etc.)
 * sin tocar el resto del sistema. La BD guarda solo la clave.
 */
public interface AlmacenArchivos {

    void guardar(String clave, byte[] datos);

    Optional<byte[]> leer(String clave);
}
