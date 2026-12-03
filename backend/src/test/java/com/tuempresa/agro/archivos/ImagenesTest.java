package com.tuempresa.agro.archivos;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;

import javax.imageio.ImageIO;

import org.junit.jupiter.api.Test;

class ImagenesTest {

    @Test
    void detectaElTipoPorLosBytesNoPorElNombre() throws IOException {
        assertThat(Imagenes.tipoContenido(imagen(10, 10, "jpg"))).isEqualTo("image/jpeg");
        assertThat(Imagenes.tipoContenido(imagen(10, 10, "png"))).isEqualTo("image/png");
        assertThat(Imagenes.tipoContenido("GIF89a....".getBytes())).isNull();
    }

    @Test
    void laMiniaturaRespetaLaOrientacionExifDelTelefono() throws IOException {
        // Foto "acostada" de 400×200 con EXIF orientación 6 (girar 90°): se ve vertical.
        byte[] foto = conOrientacion(imagen(400, 200, "jpg"), 6);
        assertThat(Imagenes.orientacionExif(foto)).isEqualTo(6);

        BufferedImage mini = ImageIO.read(new ByteArrayInputStream(Imagenes.miniatura(foto, 320)));
        assertThat(mini.getWidth()).isEqualTo(160);
        assertThat(mini.getHeight()).isEqualTo(320);

        assertThat(Imagenes.orientacionExif(imagen(10, 10, "jpg"))).isEqualTo(1);
    }

    @Test
    void noAmpliaFotosChicasYRechazaBasura() throws IOException {
        BufferedImage mini = ImageIO.read(new ByteArrayInputStream(Imagenes.miniatura(imagen(100, 50, "png"), 320)));
        assertThat(mini.getWidth()).isEqualTo(100);
        assertThatThrownBy(() -> Imagenes.miniatura("no soy una foto".getBytes(), 320))
                .isInstanceOf(IllegalArgumentException.class);
    }

    private static byte[] imagen(int w, int h, String formato) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        ImageIO.write(new BufferedImage(w, h, BufferedImage.TYPE_INT_RGB), formato, out);
        return out.toByteArray();
    }

    /** Inserta un segmento APP1 Exif (big endian) con la etiqueta Orientation tras el SOI. */
    private static byte[] conOrientacion(byte[] jpeg, int orientacion) {
        byte[] tiff = {
                'M', 'M', 0, 42, 0, 0, 0, 8,          // cabecera TIFF, IFD0 en el byte 8
                0, 1,                                  // 1 entrada
                0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, (byte) orientacion, 0, 0,  // Orientation, SHORT
                0, 0, 0, 0};                           // no hay más IFD
        byte[] exif = new byte[6 + tiff.length];
        System.arraycopy(new byte[] {'E', 'x', 'i', 'f', 0, 0}, 0, exif, 0, 6);
        System.arraycopy(tiff, 0, exif, 6, tiff.length);
        int largo = exif.length + 2;

        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(jpeg, 0, 2);                        // SOI
        out.write(0xFF);
        out.write(0xE1);
        out.write(largo >> 8);
        out.write(largo & 0xFF);
        out.write(exif, 0, exif.length);
        out.write(jpeg, 2, jpeg.length - 2);
        return out.toByteArray();
    }
}
