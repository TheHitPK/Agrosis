package com.tuempresa.agro.archivos;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Optional;

import org.springframework.stereotype.Component;

import com.tuempresa.agro.config.AgroProperties;

/** Archivos en una carpeta del servidor: {@code <directorio>/<clave>}. */
@Component
class AlmacenLocal implements AlmacenArchivos {

    private final Path raiz;

    AlmacenLocal(AgroProperties props) {
        this.raiz = Path.of(props.archivos().directorio()).toAbsolutePath().normalize();
    }

    @Override
    public void guardar(String clave, byte[] datos) {
        Path destino = resolver(clave);
        try {
            Files.createDirectories(destino.getParent());
            // Escribir aparte y mover: nunca queda un archivo a medias con la clave final.
            Path temporal = Files.createTempFile(destino.getParent(), ".subida-", ".tmp");
            Files.write(temporal, datos);
            Files.move(temporal, destino, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo guardar el archivo", e);
        }
    }

    @Override
    public Optional<byte[]> leer(String clave) {
        Path origen = resolver(clave);
        if (!Files.isRegularFile(origen)) {
            return Optional.empty();
        }
        try {
            return Optional.of(Files.readAllBytes(origen));
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo leer el archivo", e);
        }
    }

    /** Las claves las arma el sistema, pero igual se impide salir de la carpeta. */
    private Path resolver(String clave) {
        Path p = raiz.resolve(clave).normalize();
        if (!p.startsWith(raiz)) {
            throw new IllegalArgumentException("Clave de archivo inválida");
        }
        return p;
    }
}
