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
            BigDecimal alicuotaIva) {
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
            @Size(max = 2000) String observacion) {
    }

    public record AnularRequest(@NotBlank @Size(max = 500) String motivo) {
    }

    public record ItemDto(int linea, String descripcion, CategoriaGasto categoria, String categoriaEtiqueta,
                          BigDecimal cantidad, BigDecimal precioUnitario, BigDecimal alicuotaIva, BigDecimal monto,
                          BigDecimal montoUsd) {
        static ItemDto de(ItemComprobante i) {
            return new ItemDto(i.getLinea(), i.getDescripcion(), i.getCategoria(), i.getCategoria().etiqueta(),
                    i.getCantidad(), i.getPrecioUnitario(), i.getAlicuotaIva(), i.getMonto(), i.getMontoUsd());
        }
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
            List<ItemDto> items) {
    }

    // ---------- Ventas (desde los eventos VENTA de producción) ----------
    public record VentaDto(
            UUID eventoId,
            Instant fecha,
            UUID animalId,
            String identificacion,
            String nombreAnimal,
            UUID establecimientoId,
            BigDecimal pesoKg,
            BigDecimal precioUsd,
            String comprador,
            String guiaMovilizacion) {
    }

    // ---------- Resumen ----------
    public record PeriodoFinanciero(
            LocalDate inicio,
            BigDecimal gastosUsd,
            BigDecimal ventasUsd,
            BigDecimal balanceUsd,
            int cabezasVendidas,
            BigDecimal kgVendidos,
            /** Ventas sin precio registrado: el balance las subestima. */
            int ventasSinPrecio,
            Map<CategoriaGasto, BigDecimal> gastosPorCategoria) {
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
            BigDecimal balanceUsd) {
    }
}
