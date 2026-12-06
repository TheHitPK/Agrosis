package com.tuempresa.agro.archivos;

import java.time.Duration;
import java.util.UUID;

import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class ArchivoController {

    private final ArchivoService archivos;

    public ArchivoController(ArchivoService archivos) {
        this.archivos = archivos;
    }

    /** Un archivo nunca cambia (otra foto = otro id), así que se puede guardar en caché mucho tiempo. */
    @GetMapping("/api/archivos/{id}")
    public ResponseEntity<byte[]> descargar(@PathVariable UUID id,
                                            @RequestParam(defaultValue = "false") boolean miniatura) {
        ArchivoService.Contenido c = archivos.descargar(id, miniatura);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(c.tipoContenido()))
                .header("Content-Disposition", "inline")
                .cacheControl(CacheControl.maxAge(Duration.ofDays(365)).cachePrivate().immutable())
                .header("X-Content-Type-Options", "nosniff")
                .body(c.datos());
    }
}
