package com.tuempresa.agro.archivos;

import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.geom.AffineTransform;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.Iterator;

import javax.imageio.IIOImage;
import javax.imageio.ImageIO;
import javax.imageio.ImageReader;
import javax.imageio.ImageWriteParam;
import javax.imageio.ImageWriter;
import javax.imageio.stream.ImageInputStream;
import javax.imageio.stream.ImageOutputStream;

/** Validación de imágenes subidas y miniaturas (solo JDK, sin librerías). */
final class Imagenes {

    /** Fotos de teléfono: 12–50 MP. Más que esto suele ser un archivo malicioso. */
    private static final long MAX_PIXELES = 60_000_000L;

    private Imagenes() {
    }

    /** Tipo real según los primeros bytes (no se confía en lo que diga el cliente). */
    static String tipoContenido(byte[] b) {
        if (b.length > 3 && (b[0] & 0xFF) == 0xFF && (b[1] & 0xFF) == 0xD8 && (b[2] & 0xFF) == 0xFF) {
            return "image/jpeg";
        }
        if (b.length > 8 && (b[0] & 0xFF) == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G') {
            return "image/png";
        }
        return null;
    }

    /**
     * Miniatura JPEG con el lado mayor en {@code lado} px, ya girada según la
     * orientación EXIF (las fotos del teléfono suelen venir "acostadas").
     *
     * @throws IllegalArgumentException si los bytes no son una imagen legible o es demasiado grande
     */
    static byte[] miniatura(byte[] datos, int lado) {
        BufferedImage original = leer(datos);
        int orientacion = orientacionExif(datos);

        double escala = Math.min(1.0, (double) lado / Math.max(original.getWidth(), original.getHeight()));
        int w = Math.max(1, (int) Math.round(original.getWidth() * escala));
        int h = Math.max(1, (int) Math.round(original.getHeight() * escala));
        boolean girada = orientacion >= 5 && orientacion <= 8;  // 90° o 270°
        BufferedImage destino = new BufferedImage(girada ? h : w, girada ? w : h, BufferedImage.TYPE_INT_RGB);

        Graphics2D g = destino.createGraphics();
        try {
            g.setColor(Color.WHITE);  // fondo para PNG con transparencia
            g.fillRect(0, 0, destino.getWidth(), destino.getHeight());
            g.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
            g.setRenderingHint(RenderingHints.KEY_RENDERING, RenderingHints.VALUE_RENDER_QUALITY);
            g.transform(transformacionExif(orientacion, w, h));
            g.drawImage(original, 0, 0, w, h, null);
        } finally {
            g.dispose();
        }
        return jpeg(destino, 0.82f);
    }

    private static BufferedImage leer(byte[] datos) {
        try (ImageInputStream in = ImageIO.createImageInputStream(new ByteArrayInputStream(datos))) {
            Iterator<ImageReader> lectores = ImageIO.getImageReaders(in);
            if (!lectores.hasNext()) {
                throw new IllegalArgumentException("El archivo no es una imagen válida");
            }
            ImageReader lector = lectores.next();
            try {
                lector.setInput(in, true, true);
                if ((long) lector.getWidth(0) * lector.getHeight(0) > MAX_PIXELES) {
                    throw new IllegalArgumentException("La imagen es demasiado grande");
                }
                return lector.read(0);
            } finally {
                lector.dispose();
            }
        } catch (IOException | RuntimeException e) {
            if (e instanceof IllegalArgumentException iae) {
                throw iae;
            }
            throw new IllegalArgumentException("El archivo no es una imagen válida", e);
        }
    }

    private static byte[] jpeg(BufferedImage img, float calidad) {
        ImageWriter writer = ImageIO.getImageWritersByFormatName("jpeg").next();
        ByteArrayOutputStream salida = new ByteArrayOutputStream();
        try (ImageOutputStream out = ImageIO.createImageOutputStream(salida)) {
            writer.setOutput(out);
            ImageWriteParam p = writer.getDefaultWriteParam();
            p.setCompressionMode(ImageWriteParam.MODE_EXPLICIT);
            p.setCompressionQuality(calidad);
            writer.write(null, new IIOImage(img, null, null), p);
        } catch (IOException e) {
            throw new IllegalStateException("No se pudo generar la miniatura", e);
        } finally {
            writer.dispose();
        }
        return salida.toByteArray();
    }

    /** Transformación que lleva la imagen (w×h) a su orientación correcta. */
    private static AffineTransform transformacionExif(int o, int w, int h) {
        AffineTransform t = new AffineTransform();
        switch (o) {
            case 2 -> { t.translate(w, 0); t.scale(-1, 1); }
            case 3 -> { t.translate(w, h); t.rotate(Math.PI); }
            case 4 -> { t.translate(0, h); t.scale(1, -1); }
            case 5 -> { t.rotate(Math.PI / 2); t.scale(1, -1); }
            case 6 -> { t.translate(h, 0); t.rotate(Math.PI / 2); }
            case 7 -> { t.scale(-1, 1); t.translate(-h, 0); t.translate(0, w); t.rotate(-Math.PI / 2); }
            case 8 -> { t.translate(0, w); t.rotate(-Math.PI / 2); }
            default -> { }
        }
        return t;
    }

    /** Lee la etiqueta Orientation (0x0112) del EXIF de un JPEG; 1 si no hay. */
    static int orientacionExif(byte[] b) {
        if (!"image/jpeg".equals(tipoContenido(b))) {
            return 1;
        }
        int i = 2;
        while (i + 4 < b.length && (b[i] & 0xFF) == 0xFF) {
            int marcador = b[i + 1] & 0xFF;
            int largo = ((b[i + 2] & 0xFF) << 8) | (b[i + 3] & 0xFF);
            if (marcador == 0xDA) {
                break;  // empieza la imagen: no hay más metadatos
            }
            if (marcador == 0xE1 && i + 10 < b.length && b[i + 4] == 'E' && b[i + 5] == 'x' && b[i + 6] == 'i'
                    && b[i + 7] == 'f') {
                return orientacionTiff(b, i + 10, Math.min(b.length, i + 2 + largo));
            }
            i += 2 + largo;
        }
        return 1;
    }

    private static int orientacionTiff(byte[] b, int base, int fin) {
        if (base + 8 > fin) {
            return 1;
        }
        boolean little = b[base] == 'I';
        int ifd = base + leer32(b, base + 4, little);
        if (ifd + 2 > fin) {
            return 1;
        }
        int entradas = leer16(b, ifd, little);
        for (int k = 0; k < entradas; k++) {
            int e = ifd + 2 + k * 12;
            if (e + 12 > fin) {
                break;
            }
            if (leer16(b, e, little) == 0x0112) {
                int v = leer16(b, e + 8, little);
                return v >= 1 && v <= 8 ? v : 1;
            }
        }
        return 1;
    }

    private static int leer16(byte[] b, int i, boolean little) {
        int x = b[i] & 0xFF;
        int y = b[i + 1] & 0xFF;
        return little ? (y << 8) | x : (x << 8) | y;
    }

    private static int leer32(byte[] b, int i, boolean little) {
        int a = leer16(b, i, little);
        int c = leer16(b, i + 2, little);
        return little ? (c << 16) | a : (a << 16) | c;
    }
}
