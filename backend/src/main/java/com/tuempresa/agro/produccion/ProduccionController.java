package com.tuempresa.agro.produccion;

import java.io.IOException;
import java.util.List;
import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalDetalle;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.AnimalResumen;
import com.tuempresa.agro.produccion.ProduccionDtos.EspecieDto;
import com.tuempresa.agro.produccion.ProduccionDtos.EtiquetaQr;
import com.tuempresa.agro.produccion.ProduccionDtos.EventoRequest;
import com.tuempresa.agro.produccion.ProduccionDtos.RazaDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoDto;
import com.tuempresa.agro.produccion.ProduccionDtos.RodeoRequest;

@RestController
@RequestMapping("/api")
public class ProduccionController {

    private final AnimalService animales;
    private final CatalogoProduccionService catalogo;
    private final IndicadoresPesoService indicadores;

    private final IdentificacionAnimalService identificacion;
    private final PesoFotoService pesoFoto;
    private final VentaVariosService ventas;
    private final TrasladoService traslados;

    public ProduccionController(AnimalService animales, CatalogoProduccionService catalogo,
                                IndicadoresPesoService indicadores, IdentificacionAnimalService identificacion,
                                PesoFotoService pesoFoto, VentaVariosService ventas, TrasladoService traslados) {
        this.ventas = ventas;
        this.traslados = traslados;
        this.identificacion = identificacion;
        this.pesoFoto = pesoFoto;
        this.animales = animales;
        this.catalogo = catalogo;
        this.indicadores = indicadores;
    }

    // ---- Catálogos ----
    @GetMapping("/especies")
    public List<EspecieDto> especies() {
        return catalogo.especies();
    }

    @GetMapping("/razas")
    public List<RazaDto> razas(@RequestParam(defaultValue = "1") Short especieId) {
        return catalogo.razas(especieId);
    }

    // ---- Rodeos ----
    @GetMapping("/establecimientos/{establecimientoId}/rodeos")
    public List<RodeoDto> rodeos(@PathVariable UUID establecimientoId) {
        return catalogo.rodeos(establecimientoId);
    }

    @PostMapping("/establecimientos/{establecimientoId}/rodeos")
    @ResponseStatus(HttpStatus.CREATED)
    public RodeoDto crearRodeo(@PathVariable UUID establecimientoId, @Valid @RequestBody RodeoRequest req) {
        return catalogo.crearRodeo(establecimientoId, req);
    }

    // ---- Indicadores ----
    @GetMapping("/establecimientos/{establecimientoId}/indicadores/peso")
    public IndicadoresPesoService.IndicadoresPeso indicadoresPeso(
            @PathVariable UUID establecimientoId,
            @RequestParam(defaultValue = "MES") Periodo periodo,
            @RequestParam(required = false) UUID rodeoId,
            @RequestParam(required = false) CategoriaBovina categoria) {
        return indicadores.calcular(establecimientoId, periodo, rodeoId, categoria);
    }

    // ---- Animales ----
    @GetMapping("/establecimientos/{establecimientoId}/animales")
    public List<AnimalResumen> animales(@PathVariable UUID establecimientoId,
                                        @RequestParam(defaultValue = "false") boolean incluirBajas) {
        return animales.listar(establecimientoId, incluirBajas);
    }

    /** El hato por páginas, con búsqueda y categoría en el servidor (para fincas grandes). */
    @GetMapping("/establecimientos/{establecimientoId}/animales/pagina")
    public ProduccionDtos.PaginaAnimales paginaAnimales(@PathVariable UUID establecimientoId,
                                                        @RequestParam(defaultValue = "false") boolean incluirBajas,
                                                        @RequestParam(required = false) String q,
                                                        @RequestParam(required = false) String categoria,
                                                        @RequestParam(defaultValue = "0") int desde,
                                                        @RequestParam(defaultValue = "100") int tamano) {
        return animales.pagina(establecimientoId, incluirBajas, q, categoria, desde, tamano);
    }

    @PostMapping("/establecimientos/{establecimientoId}/animales")
    @ResponseStatus(HttpStatus.CREATED)
    public AnimalDetalle crearAnimal(@PathVariable UUID establecimientoId, @Valid @RequestBody AnimalRequest req) {
        return animales.crear(establecimientoId, req);
    }

    @GetMapping("/animales/{animalId}")
    public AnimalDetalle animal(@PathVariable UUID animalId) {
        return animales.detalle(animalId);
    }

    /** Foto del animal con su arete (JPG o PNG, hasta 10 MB). Devuelve la ficha. */
    @PostMapping(path = "/animales/{animalId}/foto", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public AnimalDetalle cambiarFoto(@PathVariable UUID animalId, @RequestParam("foto") MultipartFile foto)
            throws IOException {
        return identificacion.cambiarFoto(animalId, foto.getBytes());
    }

    /**
     * Peso estimado con una foto de lado y la tarjeta de referencia. No registra
     * el pesaje: la app lo confirma con un evento PESADA con {@code datos.estimacionId}.
     */
    @PostMapping(path = "/animales/{animalId}/peso-foto", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public PesoFotoService.EstimacionDto pesoPorFoto(@PathVariable UUID animalId,
                                                    @RequestParam("foto") MultipartFile foto) throws IOException {
        return pesoFoto.estimar(animalId, foto.getBytes(), foto.getOriginalFilename());
    }

    /** Lector de QR: token del arete → ficha. */
    @GetMapping("/animales/qr/{qrToken}")
    public AnimalDetalle porQr(@PathVariable UUID qrToken) {
        return identificacion.porQr(qrToken);
    }

    @GetMapping("/establecimientos/{establecimientoId}/etiquetas-qr")
    public List<EtiquetaQr> etiquetasQr(@PathVariable UUID establecimientoId,
                                        @RequestParam(required = false) UUID rodeoId) {
        return identificacion.etiquetas(establecimientoId, rodeoId);
    }

    /** Devuelve la ficha completa ya recalculada, para que la app la pinte sin otra llamada. */
    @PostMapping("/animales/{animalId}/eventos")
    @ResponseStatus(HttpStatus.CREATED)
    public AnimalDetalle registrarEvento(@PathVariable UUID animalId, @Valid @RequestBody EventoRequest req) {
        return animales.registrarEvento(animalId, req);
    }

    /** Venta de varios animales de una vez; todo o nada. Idempotente por {@code id}. */
    @PostMapping("/establecimientos/{establecimientoId}/ventas-animales")
    @ResponseStatus(HttpStatus.CREATED)
    public VentaVariosDtos.VentaVariosResultado venderVarios(@PathVariable UUID establecimientoId,
                                                            @Valid @RequestBody VentaVariosDtos.VentaVariosRequest req) {
        return ventas.vender(establecimientoId, req);
    }

    /** Traslado de animales a otra finca propia; todo o nada. Idempotente por {@code id}. */
    @PostMapping("/establecimientos/{establecimientoId}/traslados")
    @ResponseStatus(HttpStatus.CREATED)
    public TrasladoDtos.TrasladoResultado trasladar(@PathVariable UUID establecimientoId,
                                                    @Valid @RequestBody TrasladoDtos.TrasladoRequest req) {
        return traslados.trasladar(establecimientoId, req);
    }
}
