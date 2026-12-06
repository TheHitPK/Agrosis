package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.EntityManager;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.archivos.Archivo;
import com.tuempresa.agro.archivos.ArchivoService;
import com.tuempresa.agro.establecimiento.AccesoEstablecimiento;
import com.tuempresa.agro.establecimiento.Establecimiento;
import com.tuempresa.agro.establecimiento.EstablecimientoRepository;
import com.tuempresa.agro.finanzas.FinanzasDtos.ContactoDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.ContactoRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.GastoDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.GastoRequest;
import com.tuempresa.agro.finanzas.FinanzasDtos.ItemDto;
import com.tuempresa.agro.finanzas.FinanzasDtos.ItemRequest;
import com.tuempresa.agro.reportes.Periodo;
import com.tuempresa.agro.tenant.Rif;
import com.tuempresa.agro.tenant.UsuarioActual;

/** Gastos (comprobantes de COMPRA) y contactos. Solo ADMIN/GERENTE (ver controlador). */
@Service
public class GastoService {

    private static final Set<BigDecimal> ALICUOTAS = Set.of(
            BigDecimal.ZERO, BigDecimal.valueOf(8), BigDecimal.valueOf(16), BigDecimal.valueOf(31));
    /** Alícuota vigente del IGTF sobre pagos en divisas (%). */
    static final BigDecimal ALICUOTA_IGTF = BigDecimal.valueOf(3);
    private static final BigDecimal CIEN = BigDecimal.valueOf(100);

    private final ComprobanteRepository comprobantes;
    private final ContactoRepository contactos;
    private final EstablecimientoRepository establecimientos;
    private final AccesoEstablecimiento acceso;
    private final ImputacionGastos imputacion;
    private final ArchivoService archivos;
    private final EntityManager em;

    public GastoService(ComprobanteRepository comprobantes, ContactoRepository contactos,
                        EstablecimientoRepository establecimientos, AccesoEstablecimiento acceso,
                        ImputacionGastos imputacion, ArchivoService archivos, EntityManager em) {
        this.comprobantes = comprobantes;
        this.contactos = contactos;
        this.establecimientos = establecimientos;
        this.acceso = acceso;
        this.imputacion = imputacion;
        this.archivos = archivos;
        this.em = em;
    }

    // ------------------------------------------------------------------ contactos

    @Transactional(readOnly = true)
    public List<ContactoDto> contactos(Contacto.Tipo tipo) {
        UsuarioActual u = UsuarioActual.requerido();
        return contactos.findByClienteIdAndActivoTrueOrderByNombre(u.clienteId()).stream()
                .filter(c -> tipo == null || c.getTipo() == tipo || c.getTipo() == Contacto.Tipo.AMBOS)
                .map(ContactoDto::de)
                .toList();
    }

    @Transactional
    public ContactoDto crearContacto(ContactoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        String rif = Rif.normalizar(r.rif());
        if (rif != null && contactos.findByClienteIdAndRif(u.clienteId(), rif).isPresent()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Ya existe un contacto con el RIF " + rif);
        }
        return ContactoDto.de(contactos.save(new Contacto(u.clienteId(), r.tipo(), r.nombre().trim(), rif,
                vacioANull(r.telefono()), vacioANull(r.email()))));
    }

    // ------------------------------------------------------------------ gastos

    @Transactional
    public GastoDto registrar(GastoRequest r) {
        UsuarioActual u = UsuarioActual.requerido();
        if (r.establecimientoId() != null) {
            acceso.verificarEscritura(r.establecimientoId());
        }
        if (r.fecha().isAfter(LocalDate.now(Periodo.ZONA))) {
            throw invalido("La fecha del gasto no puede ser futura");
        }
        BigDecimal tasa = r.tasaBcv();
        if (r.moneda() == Comprobante.Moneda.VES && tasa == null) {
            throw invalido("Indica la tasa BCV del día para un gasto en bolívares");
        }

        Contacto proveedor = null;
        if (r.contactoId() != null) {
            proveedor = contactos.findByIdAndClienteId(r.contactoId(), u.clienteId())
                    .orElseThrow(() -> invalido("Proveedor inexistente"));
        }
        String numero = vacioANull(r.numeroDocumento());
        if (proveedor != null && numero != null
                && comprobantes.existeDocumento(u.clienteId(), Comprobante.Tipo.COMPRA, proveedor.getId(), numero)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "La factura " + numero + " de " + proveedor.getNombre() + " ya está registrada");
        }

        Comprobante c = new Comprobante(u.clienteId(), Comprobante.Tipo.COMPRA, r.establecimientoId(), proveedor,
                r.fecha(), numero, vacioANull(r.numeroControl()), r.moneda(), tasa, vacioANull(r.observacion()), u.id());
        int linea = 1;
        for (ItemRequest i : r.items()) {
            BigDecimal iva = i.alicuotaIva() == null ? BigDecimal.ZERO : i.alicuotaIva().stripTrailingZeros();
            if (ALICUOTAS.stream().noneMatch(a -> a.compareTo(iva) == 0)) {
                throw invalido("Alícuota de IVA inválida: " + i.alicuotaIva() + " (use 0, 8, 16 o 31)");
            }
            validarDestino(u, r.establecimientoId(), i);
            c.agregar(new ItemComprobante(c, linea++, i.descripcion().trim(), i.categoria(), i.cantidad(),
                    i.precioUnitario(), iva, i.destino(), i.destinoId(), false));
        }
        agregarIgtf(c, r, linea);
        em.persist(c);
        em.flush(); // asigna creado_en y valida restricciones antes de responder
        em.refresh(c);
        return dto(c, u.clienteId());
    }

    /**
     * IGTF: 3 % sobre lo pagado en divisas (por defecto, el total de la factura
     * con IVA). Va como una línea más de IMPUESTOS, así cuenta en todos los
     * reportes; si todas las líneas van al mismo destino, el IGTF también.
     */
    private void agregarIgtf(Comprobante c, GastoRequest r, int linea) {
        if (!Boolean.TRUE.equals(r.pagoDivisas())) {
            if (r.baseIgtf() != null) {
                throw invalido("La base del IGTF solo aplica a un pago en divisas");
            }
            return;
        }
        BigDecimal subtotal = c.getTotal();
        BigDecimal base = r.baseIgtf() != null ? r.baseIgtf().setScale(2, RoundingMode.HALF_UP) : subtotal;
        if (base.compareTo(subtotal) > 0) {
            throw invalido("Lo pagado en divisas no puede superar el total de la factura");
        }
        BigDecimal igtf = base.multiply(ALICUOTA_IGTF).divide(CIEN, 2, RoundingMode.HALF_UP);
        if (igtf.signum() == 0) {
            return;
        }
        ItemComprobante primera = c.getItems().getFirst();
        boolean mismo = primera.getDestino() != null && c.getItems().stream()
                .allMatch(i -> i.getDestino() == primera.getDestino() && primera.getDestinoId().equals(i.getDestinoId()));
        c.fijarBaseIgtf(base);
        c.agregar(new ItemComprobante(c, linea, "IGTF " + ALICUOTA_IGTF.toPlainString() + " %",
                CategoriaGasto.IMPUESTOS, BigDecimal.ONE, igtf, BigDecimal.ZERO,
                mismo ? primera.getDestino() : null, mismo ? primera.getDestinoId() : null, true));
    }

    private void validarDestino(UsuarioActual u, UUID establecimientoId, ItemRequest i) {
        if (i.destino() == null && i.destinoId() == null) {
            return;
        }
        if (i.destino() == null || i.destinoId() == null) {
            throw invalido("Indica a qué se imputa la línea «" + i.descripcion().trim() + "» (tipo e id)");
        }
        if (establecimientoId == null) {
            throw invalido("Para imputar una línea a un rodeo, animal, lote o máquina, el gasto tiene que ser de una finca");
        }
        UUID finca = imputacion.establecimientoDe(u.clienteId(), i.destino(), i.destinoId()).orElse(null);
        if (!establecimientoId.equals(finca)) {
            throw invalido("«" + i.descripcion().trim() + "» se imputa a algo que no es de la finca del gasto");
        }
    }

    /** Foto o PDF de la factura; reemplaza a la anterior. */
    @Transactional
    public GastoDto adjuntarFactura(UUID id, byte[] datos) {
        UsuarioActual u = UsuarioActual.requerido();
        Comprobante c = buscar(id, u);
        if (c.getEstado() == Comprobante.Estado.ANULADO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El gasto está anulado");
        }
        Archivo a = archivos.guardarDocumento(u, c.getEstablecimientoId(), Archivo.Proposito.FACTURA, datos);
        c.adjuntarFactura(a.getId());
        em.flush();
        return dto(c, u.clienteId());
    }

    @Transactional(readOnly = true)
    public List<GastoDto> listar(UUID establecimientoId, LocalDate desde, LocalDate hasta) {
        UsuarioActual u = UsuarioActual.requerido();
        if (establecimientoId != null) {
            acceso.verificarLectura(establecimientoId);
        }
        LocalDate fin = hasta != null ? hasta.plusDays(1) : LocalDate.now(Periodo.ZONA).plusDays(1);
        LocalDate inicio = desde != null ? desde : fin.minusMonths(3);
        List<Comprobante> lista = establecimientoId == null
                ? comprobantes.compras(u.clienteId(), inicio, fin)
                : comprobantes.comprasDe(u.clienteId(), inicio, fin, establecimientoId);
        return dtos(lista, u.clienteId());
    }

    @Transactional(readOnly = true)
    public GastoDto detalle(UUID id) {
        UsuarioActual u = UsuarioActual.requerido();
        return dto(buscar(id, u), u.clienteId());
    }

    @Transactional
    public GastoDto anular(UUID id, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        Comprobante c = buscar(id, u);
        if (c.getEstado() == Comprobante.Estado.ANULADO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El gasto ya está anulado");
        }
        c.anular(motivo.trim());
        return dto(c, u.clienteId());
    }

    @Transactional(readOnly = true)
    public BigDecimal ultimaTasa() {
        return comprobantes.ultimaTasa(UsuarioActual.requerido().clienteId()).orElse(null);
    }

    // ------------------------------------------------------------------ auxiliares

    private Comprobante buscar(UUID id, UsuarioActual u) {
        return comprobantes.findByIdAndClienteId(id, u.clienteId())
                .filter(c -> c.getTipo() == Comprobante.Tipo.COMPRA)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Gasto no encontrado"));
    }

    private Map<UUID, String> nombresEstablecimientos(UUID clienteId) {
        return establecimientos.findByClienteIdOrderByNombre(clienteId).stream()
                .collect(Collectors.toMap(Establecimiento::getId, Establecimiento::getNombre));
    }

    private GastoDto dto(Comprobante c, UUID clienteId) {
        return dtos(List.of(c), clienteId).getFirst();
    }

    /** Arma varios DTO resolviendo de una vez los nombres de fincas y destinos y el tipo de cada factura. */
    private List<GastoDto> dtos(List<Comprobante> lista, UUID clienteId) {
        Map<UUID, String> fincas = nombresEstablecimientos(clienteId);
        Map<UUID, String> destinos = imputacion.nombres(clienteId,
                lista.stream().flatMap(c -> c.getItems().stream()).toList());
        Map<UUID, String> tipos = archivos.tipos(
                lista.stream().map(Comprobante::getFacturaId).filter(java.util.Objects::nonNull).toList());
        return lista.stream().map(c -> new GastoDto(c.getId(), c.getFecha(), c.getEstablecimientoId(),
                c.getEstablecimientoId() == null ? null : fincas.get(c.getEstablecimientoId()),
                ContactoDto.de(c.getContacto()), c.getNumeroDocumento(), c.getNumeroControl(), c.getMoneda(),
                c.getTasaBcv(), c.getTotal(), c.getTotalUsd(), c.getEstado(), c.getMotivoAnulacion(),
                c.getObservacion(), c.getCreadoEn(),
                c.getItems().stream().map(i -> ItemDto.de(i, destinos)).toList(),
                c.getBaseIgtf(), c.getFacturaId(), c.getFacturaId() == null ? null : tipos.get(c.getFacturaId())))
                .toList();
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
