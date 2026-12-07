package com.tuempresa.agro.finanzas;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import com.tuempresa.agro.reportes.Periodo;

public final class FinanzasDtos {

    private FinanzasDtos() {
    }

    // ---------- Contactos ----------
    public record ContactoRequest(
            @NotNull Contacto.Tipo tipo,
            @NotBlank @Size(max = 200) String nombre,
            @Pattern(regexp = "^[VEJPGvejpg]-?\\d{8}-?\\d$", message = "RIF inválido (ej. J-12345678-9)") String rif,
            @Size(max = 30) String telefono,
            @Email @Size(max = 254) String email) {
    }

    public record ContactoDto(UUID id, Contacto.Tipo tipo, String nombre, String rif, String telefono, String email) {
        static ContactoDto de(Contacto c) {
            return c == null ? null
                    : new ContactoDto(c.getId(), c.getTipo(), c.getNombre(), c.getRif(), c.getTelefono(), c.getEmail());
        }
    }

    // ---------- Gastos ----------
    public record ItemRequest(
            @NotBlank @Size(max = 200) String descripcion,
            @NotNull CategoriaGasto categoria,
            @NotNull @Positive @DecimalMax("999999999") BigDecimal cantidad,
            @NotNull @PositiveOrZero @DecimalMax("999999999999") BigDecimal precioUnitario,
            /** 0 (exento), 8, 16 o 31. */
            BigDecimal alicuotaIva,
            /** Opcional: rodeo, animal, lote o activo de la misma finca. */
            Destino destino,
            UUID destinoId) {
    }

    public record GastoRequest(
            @NotNull LocalDate fecha,
            /** Null = gasto general de la empresa. */
            UUID establecimientoId,
            UUID contactoId,
            @Size(max = 30) String numeroDocumento,
            @Size(max = 30) String numeroControl,
            @NotNull Comprobante.Moneda moneda,
            /** Bs por USD; obligatoria si la moneda es VES. */
            @Positive BigDecimal tasaBcv,
            @NotEmpty @Size(max = 50) List<@Valid ItemRequest> items,
            @Size(max = 2000) String observacion,
            /** Pagado en divisas: se agrega la línea de IGTF (3 %). */
            Boolean pagoDivisas,
            /** Parte pagada en divisas (moneda del comprobante); null = todo el total. */
            @Positive @DecimalMax("999999999999") BigDecimal baseIgtf) {
    }

    public record AnularRequest(@NotBlank @Size(max = 500) String motivo) {
    }

    public record ItemDto(int linea, String descripcion, CategoriaGasto categoria, String categoriaEtiqueta,
                          BigDecimal cantidad, BigDecimal precioUnitario, BigDecimal alicuotaIva, BigDecimal monto,
                          BigDecimal montoUsd, Destino destino, UUID destinoId, String destinoNombre,
                          boolean esIgtf) {
        static ItemDto de(ItemComprobante i, Map<UUID, String> nombresDestino) {
            return new ItemDto(i.getLinea(), i.getDescripcion(), i.getCategoria(), i.getCategoria().etiqueta(),
                    i.getCantidad(), i.getPrecioUnitario(), i.getAlicuotaIva(), i.getMonto(), i.getMontoUsd(),
                    i.getDestino(), i.getDestinoId(),
                    i.getDestinoId() == null ? null : nombresDestino.get(i.getDestinoId()), i.isEsIgtf());
        }
    }

    /** Línea de gasto imputada a un activo o a un lote, para su ficha. */
    public record LineaImputada(UUID gastoId, LocalDate fecha, String descripcion, CategoriaGasto categoria,
                                String categoriaEtiqueta, String proveedor, BigDecimal montoUsd) {
    }

    /** Lo gastado en un activo o lote: total y las líneas más recientes. */
    public record GastosImputados(BigDecimal totalUsd, BigDecimal ultimos12MesesUsd, int lineas,
                                  List<LineaImputada> recientes) {
    }

    public record GastoDto(
            UUID id,
            LocalDate fecha,
            UUID establecimientoId,
            String establecimientoNombre,
            ContactoDto proveedor,
            String numeroDocumento,
            String numeroControl,
            Comprobante.Moneda moneda,
            BigDecimal tasaBcv,
            BigDecimal total,
            BigDecimal totalUsd,
            Comprobante.Estado estado,
            String motivoAnulacion,
            String observacion,
            Instant creadoEn,
            List<ItemDto> items,
            BigDecimal baseIgtf,
            /** Foto o PDF de la factura: GET /api/archivos/{facturaId}. */
            UUID facturaId,
            String facturaTipo) {
    }

    // ---------- Ventas (desde los eventos VENTA de producción) ----------
    /** Qué se vendió: un animal, animales de un lote o huevos de un lote de postura. */
    public enum TipoVenta { ANIMAL, LOTE, HUEVOS }

    // ---------- Notas de entrega (no fiscales) ----------
    public record NotaEntregaRequest(
            /** Lo genera la app: reenviar no crea otra nota. */
            @NotNull UUID id,
            @NotNull UUID establecimientoId,
            @NotNull UUID contactoId,
            /** Null = hoy. */
            LocalDate fecha,
            /** Bs por USD, para mostrar el equivalente (opcional). */
            @Positive BigDecimal tasaBcv,
            /** Las ventas que respalda (eventos VENTA / VENTA_HUEVOS). */
            @NotEmpty @Size(max = 200) List<@NotNull UUID> eventoIds,
            @Size(max = 300) String direccion,
            @Size(max = 1000) String observacion) {
    }

    public record LineaNotaDto(int linea, UUID eventoId, TipoVenta origen, String descripcion, int cantidad,
                               BigDecimal pesoKg, BigDecimal montoUsd, BigDecimal montoBs) {
    }

    public record NotaEntregaDto(
            UUID id,
            /** "NE-000012". */
            String numero,
            LocalDate fecha,
            /** EMITIDA o ANULADA. */
            String estado,
            String motivoAnulacion,
            UUID establecimientoId,
            String finca,
            /** Municipio y estado de la finca, si los tiene. */
            String fincaUbicacion,
            String emisor,
            String emisorRif,
            UUID contactoId,
            String receptor,
            String receptorRif,
            String receptorTelefono,
            String receptorDireccion,
            BigDecimal tasaBcv,
            BigDecimal totalUsd,
            /** Null sin tasa. */
            BigDecimal totalBs,
            String observacion,
            List<LineaNotaDto> lineas,
            Instant creadoEn) {
    }

    public record NotaResumenDto(UUID id, String numero, LocalDate fecha, String estado, UUID establecimientoId,
                                 String finca, String receptor, BigDecimal totalUsd, int lineas) {
    }

    public record VentaDto(
            UUID eventoId,
            Instant fecha,
            /** Null en ventas de lotes. */
            UUID animalId,
            /** Identificación del animal o código del lote. */
            String identificacion,
            String nombreAnimal,
            UUID establecimientoId,
            BigDecimal pesoKg,
            BigDecimal precioUsd,
            String comprador,
            String guiaMovilizacion,
            TipoVenta tipo,
            /** Null en ventas de animales. */
            UUID loteId,
            /** Cabezas (1 en un animal) o huevos. */
            int cantidad,
            /** Nota de entrega vigente que la respalda (null si no tiene). */
            UUID notaId,
            String notaNumero) {
    }

    // ---------- Resumen ----------
    /**
     * Balance = ventas + alquileres cobrados − gastos − alquileres pagados. Los
     * alquileres cuentan por caja (los PAGO registrados), no por lo devengado.
     */
    public record PeriodoFinanciero(
            LocalDate inicio,
            BigDecimal gastosUsd,
            BigDecimal ventasUsd,
            BigDecimal balanceUsd,
            int cabezasVendidas,
            BigDecimal kgVendidos,
            /** Ventas sin precio registrado: el balance las subestima. */
            int ventasSinPrecio,
            Map<CategoriaGasto, BigDecimal> gastosPorCategoria,
            /** Pagos recibidos de alquileres DADOS (incluye pastaje). */
            BigDecimal alquileresCobradosUsd,
            /** Pagos hechos de alquileres TOMADOS. */
            BigDecimal alquileresPagadosUsd) {
    }

    public record TotalCategoria(CategoriaGasto categoria, String etiqueta, BigDecimal totalUsd) {
    }

    public record ResumenFinanciero(
            Periodo periodo,
            UUID establecimientoId,
            List<PeriodoFinanciero> periodos,
            List<TotalCategoria> gastosPorCategoria,
            BigDecimal totalGastosUsd,
            BigDecimal totalVentasUsd,
            BigDecimal balanceUsd,
            BigDecimal totalAlquileresCobradosUsd,
            BigDecimal totalAlquileresPagadosUsd) {
    }
}
