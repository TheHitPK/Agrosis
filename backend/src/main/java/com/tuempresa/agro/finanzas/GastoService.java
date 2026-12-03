package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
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

    private final ComprobanteRepository comprobantes;
    private final ContactoRepository contactos;
    private final EstablecimientoRepository establecimientos;
    private final AccesoEstablecimiento acceso;
    private final EntityManager em;

    public GastoService(ComprobanteRepository comprobantes, ContactoRepository contactos,
                        EstablecimientoRepository establecimientos, AccesoEstablecimiento acceso, EntityManager em) {
        this.comprobantes = comprobantes;
        this.contactos = contactos;
        this.establecimientos = establecimientos;
        this.acceso = acceso;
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
            c.agregar(new ItemComprobante(c, linea++, i.descripcion().trim(), i.categoria(), i.cantidad(),
                    i.precioUnitario(), iva));
        }
        em.persist(c);
        em.flush(); // asigna creado_en y valida restricciones antes de responder
        em.refresh(c);
        return dto(c, nombresEstablecimientos(u.clienteId()));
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
        Map<UUID, String> nombres = nombresEstablecimientos(u.clienteId());
        return lista.stream().map(c -> dto(c, nombres)).toList();
    }

    @Transactional(readOnly = true)
    public GastoDto detalle(UUID id) {
        UsuarioActual u = UsuarioActual.requerido();
        return dto(buscar(id, u), nombresEstablecimientos(u.clienteId()));
    }

    @Transactional
    public GastoDto anular(UUID id, String motivo) {
        UsuarioActual u = UsuarioActual.requerido();
        Comprobante c = buscar(id, u);
        if (c.getEstado() == Comprobante.Estado.ANULADO) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "El gasto ya está anulado");
        }
        c.anular(motivo.trim());
        return dto(c, nombresEstablecimientos(u.clienteId()));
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

    static GastoDto dto(Comprobante c, Map<UUID, String> nombres) {
        return new GastoDto(c.getId(), c.getFecha(), c.getEstablecimientoId(),
                c.getEstablecimientoId() == null ? null : nombres.get(c.getEstablecimientoId()),
                ContactoDto.de(c.getContacto()), c.getNumeroDocumento(), c.getNumeroControl(), c.getMoneda(),
                c.getTasaBcv(), c.getTotal(), c.getTotalUsd(), c.getEstado(), c.getMotivoAnulacion(),
                c.getObservacion(), c.getCreadoEn(), c.getItems().stream().map(ItemDto::de).toList());
    }

    private static String vacioANull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static ResponseStatusException invalido(String mensaje) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, mensaje);
    }
}
