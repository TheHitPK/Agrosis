package com.tuempresa.agro.produccion;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import javax.imageio.ImageIO;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.web.client.HttpClientErrorException;

import com.tuempresa.agro.IntegracionBase;

/** Foto del animal con su arete, QR del arete y hoja de etiquetas. */
class FotoQrIntegracionTest extends IntegracionBase {

    String token;
    String finca;
    String rodeo;

    @BeforeEach
    void preparar() {
        token = tokenNuevoCliente("Hato Fotos");
        finca = (String) post(token, "/api/establecimientos", Map.of("nombre", "Hato Fotos")).get("id");
        rodeo = (String) post(token, ruta("/rodeos"), Map.of("nombre", "Cría", "proposito", "CRIA")).get("id");
    }

    @Test
    void subirFotoLaMuestraEnLaFichaYSeDescargaConMiniatura() throws IOException {
        String id = vaca("V-1");
        byte[] foto = jpeg(1200, 800);

        Map<String, Object> ficha = subirFoto(token, id, foto, "arete.jpg");
        String fotoId = (String) ((Map<?, ?>) ficha.get("animal")).get("fotoId");
        assertThat(fotoId).isNotNull();

        // El listado también la trae (para la miniatura).
        assertThat(getLista(token, ruta("/animales"))).singleElement()
                .satisfies(a -> assertThat(a.get("fotoId")).isEqualTo(fotoId));

        ResponseEntity<byte[]> original = descargar(token, fotoId, false);
        assertThat(original.getBody()).isEqualTo(foto);
        assertThat(original.getHeaders().getContentType()).isEqualTo(MediaType.IMAGE_JPEG);

        BufferedImage mini = ImageIO.read(new ByteArrayInputStream(descargar(token, fotoId, true).getBody()));
        assertThat(mini.getWidth()).isEqualTo(320);
        assertThat(mini.getHeight()).isEqualTo(213);

        // Cambiar la foto: otro archivo, la ficha apunta al nuevo.
        Map<String, Object> otra = subirFoto(token, id, png(400, 400), "nueva.png");
        assertThat(((Map<?, ?>) otra.get("animal")).get("fotoId")).isNotEqualTo(fotoId);
    }

    @Test
    void rechazaArchivosQueNoSonFotos() {
        String id = vaca("V-2");
        assertThatThrownBy(() -> subirFoto(token, id, "<script>alert(1)</script>".getBytes(), "foto.jpg"))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST));
        // Cabecera JPEG pero contenido roto.
        byte[] roto = {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, 0, 1, 2, 3, 4, 5};
        assertThatThrownBy(() -> subirFoto(token, id, roto, "foto.jpg"))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST));
    }

    @Test
    void elQrAbreLaFichaSoloDentroDeLaMismaCuenta() throws IOException {
        String id = vaca("V-3");
        Map<String, Object> ficha = get(token, "/api/animales/" + id);
        String qrToken = (String) ficha.get("qrToken");
        assertThat((String) ficha.get("qrUrl")).endsWith("/#/a/" + qrToken);

        Map<String, Object> porQr = get(token, "/api/animales/qr/" + qrToken);
        assertThat(((Map<?, ?>) porQr.get("animal")).get("identificacion")).isEqualTo("V-3");

        String fotoId = (String) ((Map<?, ?>) subirFoto(token, id, jpeg(100, 100), "a.jpg").get("animal")).get("fotoId");

        // Un vecino que encuentra el arete no ve nada: ni la ficha ni la foto.
        String vecino = tokenNuevoCliente("Vecino");
        assertThatThrownBy(() -> get(vecino, "/api/animales/qr/" + qrToken))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND));
        assertThatThrownBy(() -> descargar(vecino, fotoId, false))
                .isInstanceOfSatisfying(HttpClientErrorException.class,
                        e -> assertThat(e.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND));
    }

    @Test
    void hojaDeEtiquetasPorRodeo() {
        vaca("V-20");
        vaca("V-10");
        post(token, ruta("/animales"), Map.of("identificacion", "T-1", "sexo", "M", "origen", "COMPRA",
                "fechaNacimiento", LocalDate.now().minusYears(5).toString()));

        List<Map<String, Object>> todas = getLista(token, ruta("/etiquetas-qr"));
        assertThat(todas).extracting(e -> e.get("identificacion")).containsExactly("T-1", "V-10", "V-20");

        List<Map<String, Object>> cria = getLista(token, ruta("/etiquetas-qr?rodeoId=" + rodeo));
        assertThat(cria).extracting(e -> e.get("identificacion")).containsExactly("V-10", "V-20");
        assertThat(cria.getFirst().get("rodeo")).isEqualTo("Cría");
        assertThat((String) cria.getFirst().get("qrUrl")).contains("/#/a/");
    }

    // ---------------------------------------------------------------- helpers

    private Map<String, Object> subirFoto(String tk, String animalId, byte[] bytes, String nombre) {
        LinkedMultiValueMap<String, Object> form = new LinkedMultiValueMap<>();
        form.add("foto", new ByteArrayResource(bytes) {
            @Override
            public String getFilename() {
                return nombre;
            }
        });
        return http.post().uri("/api/animales/" + animalId + "/foto").header("Authorization", "Bearer " + tk)
                .contentType(MediaType.MULTIPART_FORM_DATA).body(form).retrieve().body(MAPA);
    }

    private ResponseEntity<byte[]> descargar(String tk, String archivoId, boolean miniatura) {
        return http.get().uri("/api/archivos/" + archivoId + "?miniatura=" + miniatura)
                .header("Authorization", "Bearer " + tk).retrieve().toEntity(byte[].class);
    }

    private String ruta(String s) {
        return "/api/establecimientos/" + finca + s;
    }

    private String vaca(String identificacion) {
        return (String) ((Map<?, ?>) post(token, ruta("/animales"), Map.of("identificacion", identificacion,
                "sexo", "H", "origen", "INVENTARIO_INICIAL", "rodeoId", rodeo, "partosPrevios", 1,
                "fechaNacimiento", LocalDate.now().minusYears(4).toString())).get("animal")).get("id");
    }

    static byte[] jpeg(int w, int h) throws IOException {
        return imagen(w, h, "jpg");
    }

    static byte[] png(int w, int h) throws IOException {
        return imagen(w, h, "png");
    }

    private static byte[] imagen(int w, int h, String formato) throws IOException {
        BufferedImage img = new BufferedImage(w, h, BufferedImage.TYPE_INT_RGB);
        Graphics2D g = img.createGraphics();
        g.setColor(new Color(0x5F, 0xA3, 0x6A));
        g.fillRect(0, 0, w, h);
        g.setColor(Color.YELLOW);
        g.fillOval(w / 4, h / 4, w / 2, h / 2);  // "el arete"
        g.dispose();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        ImageIO.write(img, formato, out);
        return out.toByteArray();
    }
}
