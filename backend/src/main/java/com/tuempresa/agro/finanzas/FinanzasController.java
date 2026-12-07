package com.tuempresa.agro.finanzas;

import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import jakarta.validation.Valid;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.tuempresa.agro.finanzas.FinanzasDtos.AnularRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.ContactoDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.ContactoRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.GastoDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.GastoRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaEntregaDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaEntregaRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.NotaResumenDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.ResumenFinanciero;
import com.tuempresa.agro.finanzas.FinanzasDtos.VentaDto;
import com.tuempresa.agro.reportes.Periodo;

/** Finanzas internas (5a). Los montos de dinero solo los ven ADMIN y GERENTE. */
@RestController
@RequestMapping("/api")
@PreAuthorize("hasAnyRole('ADMIN', 'GERENTE')")
public class FinanzasController {

    private final GastoService gastos;
    private final ResumenFinancieroService resumen;
    private final NotaEntregaService notas;

    public FinanzasController(GastoService gastos, ResumenFinancieroService resumen, NotaEntregaService notas) {
        this.gastos = gastos;
        this.resumen = resumen;
        this.notas = notas;
    }

    // ---- Contactos ----
    @GetMapping("/contactos")
    public List<ContactoDto> contactos(@RequestParam(required = false) Contacto.Tipo tipo) {
        return gastos.contactos(tipo);
    }

    @PostMapping("/contactos")
    @ResponseStatus(HttpStatus.CREATED)
    public ContactoDto crearContacto(@Valid @RequestBody ContactoRequest req) {
        return gastos.crearContacto(req);
    }

    // ---- Gastos ----
    @GetMapping("/finanzas/gastos")
    public List<GastoDto> listarGastos(
            @RequestParam(required = false) UUID establecimientoId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta) {
        return gastos.listar(establecimientoId, desde, hasta);
    }

    @PostMapping("/finanzas/gastos")
    @ResponseStatus(HttpStatus.CREATED)
    public GastoDto registrarGasto(@Valid @RequestBody GastoRequest req) {
        return gastos.registrar(req);
    }

    @GetMapping("/finanzas/gastos/{id}")
    public GastoDto gasto(@PathVariable UUID id) {
        return gastos.detalle(id);
    }

    /** Foto (JPG/PNG) o PDF de la factura, hasta 10 MB. Reemplaza la anterior. */
    @PostMapping(path = "/finanzas/gastos/{id}/factura", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public GastoDto adjuntarFactura(@PathVariable UUID id, @RequestParam("archivo") MultipartFile archivo)
            throws IOException {
        return gastos.adjuntarFactura(id, archivo.getBytes());
    }

    @PostMapping("/finanzas/gastos/{id}/anular")
    public GastoDto anularGasto(@PathVariable UUID id, @Valid @RequestBody AnularRequest req) {
        return gastos.anular(id, req.motivo());
    }

    /** Última tasa BCV usada (para proponerla en el formulario). */
    @GetMapping("/finanzas/tasa-reciente")
    public Map<String, BigDecimal> tasaReciente() {
        BigDecimal tasa = gastos.ultimaTasa();
        return tasa == null ? Map.of() : Map.of("tasaBcv", tasa);
    }

    // ---- Ventas y resumen ----
    @GetMapping("/finanzas/ventas")
    public List<VentaDto> ventas(
            @RequestParam(required = false) UUID establecimientoId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta) {
        return resumen.ventas(establecimientoId, desde, hasta);
    }

    // ---- Notas de entrega (no fiscales) ----
    @GetMapping("/finanzas/notas")
    public List<NotaResumenDto> notas(@RequestParam(required = false) UUID establecimientoId,
                                      @RequestParam(defaultValue = "false") boolean incluirAnuladas) {
        return notas.listar(establecimientoId, incluirAnuladas);
    }

    @PostMapping("/finanzas/notas")
    @ResponseStatus(HttpStatus.CREATED)
    public NotaEntregaDto emitirNota(@Valid @RequestBody NotaEntregaRequest req) {
        return notas.emitir(req);
    }

    @GetMapping("/finanzas/notas/{id}")
    public NotaEntregaDto nota(@PathVariable UUID id) {
        return notas.detalle(id);
    }

    @PostMapping("/finanzas/notas/{id}/anular")
    public NotaEntregaDto anularNota(@PathVariable UUID id, @Valid @RequestBody AnularRequest req) {
        return notas.anular(id, req.motivo());
    }

    @GetMapping("/finanzas/resumen")
    public ResumenFinanciero resumen(@RequestParam(defaultValue = "MES") Periodo periodo,
                                     @RequestParam(required = false) UUID establecimientoId) {
        return resumen.resumen(periodo, establecimientoId);
    }
}
