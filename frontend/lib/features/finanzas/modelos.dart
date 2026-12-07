/// Modelos de finanzas (espejo de FinanzasDtos del backend).
library;

import 'package:flutter/material.dart';

enum CategoriaGasto {
  medicamentos('MEDICAMENTOS', 'Medicamentos', Icons.medication_outlined),
  veterinario('VETERINARIO', 'Servicio veterinario', Icons.medical_services_outlined),
  alimento('ALIMENTO', 'Alimento y suplementos', Icons.grass_outlined),
  manoDeObra('MANO_DE_OBRA', 'Mano de obra', Icons.engineering_outlined),
  combustible('COMBUSTIBLE', 'Combustible', Icons.local_gas_station_outlined),
  mantenimiento('MANTENIMIENTO', 'Mantenimiento y reparaciones', Icons.build_outlined),
  servicios('SERVICIOS', 'Servicios (luz, agua, internet)', Icons.bolt_outlined),
  transporte('TRANSPORTE', 'Transporte y fletes', Icons.local_shipping_outlined),
  compraAnimales('COMPRA_ANIMALES', 'Compra de animales', Icons.pets_outlined),
  impuestos('IMPUESTOS', 'Impuestos y tasas', Icons.account_balance_outlined),
  otros('OTROS', 'Otros', Icons.more_horiz_rounded);

  const CategoriaGasto(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static CategoriaGasto desde(String c) => CategoriaGasto.values.firstWhere((x) => x.codigo == c);
}

enum Moneda {
  usd('USD', 'USD', r'$'),
  ves('VES', 'Bolívares', 'Bs');

  const Moneda(this.codigo, this.etiqueta, this.simbolo);
  final String codigo;
  final String etiqueta;
  final String simbolo;

  static Moneda desde(String c) => Moneda.values.firstWhere((m) => m.codigo == c);
}

/// Alícuotas de IVA válidas en Venezuela (0 = exento).
const alicuotasIva = [0, 8, 16, 31];

/// IGTF sobre pagos en divisas (%). Debe coincidir con GastoService.ALICUOTA_IGTF.
const alicuotaIgtf = 3;

/// A qué se imputa una línea de gasto dentro de su finca.
enum Destino {
  rodeo('RODEO', 'Rodeo', Icons.groups_outlined),
  animal('ANIMAL', 'Animal', Icons.pets_outlined),
  lote('LOTE', 'Lote', Icons.egg_outlined),
  activo('ACTIVO', 'Máquina o equipo', Icons.agriculture_outlined);

  const Destino(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static Destino? desde(String? c) => c == null ? null : Destino.values.firstWhere((d) => d.codigo == c);
}

/// Una opción para imputar: el rodeo, animal, lote o activo concreto.
class OpcionDestino {
  const OpcionDestino(this.destino, this.id, this.nombre);

  final Destino destino;
  final String id;
  final String nombre;

  @override
  bool operator ==(Object other) => other is OpcionDestino && other.destino == destino && other.id == id;

  @override
  int get hashCode => Object.hash(destino, id);
}

/// Línea de gasto imputada a un activo o lote (en su ficha).
class LineaImputada {
  LineaImputada.desdeJson(Map<String, dynamic> j)
      : gastoId = j['gastoId'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        descripcion = j['descripcion'] as String,
        categoria = CategoriaGasto.desde(j['categoria'] as String),
        proveedor = j['proveedor'] as String?,
        montoUsd = (j['montoUsd'] as num).toDouble();

  final String gastoId;
  final DateTime fecha;
  final String descripcion;
  final CategoriaGasto categoria;
  final String? proveedor;
  final double montoUsd;
}

/// Lo gastado en un activo o un lote (solo llega a quien gestiona).
class GastosImputados {
  GastosImputados.desdeJson(Map<String, dynamic> j)
      : totalUsd = (j['totalUsd'] as num).toDouble(),
        ultimos12MesesUsd = (j['ultimos12MesesUsd'] as num).toDouble(),
        lineas = j['lineas'] as int,
        recientes = [
          for (final l in j['recientes'] as List<dynamic>) LineaImputada.desdeJson(l as Map<String, dynamic>)
        ];

  static GastosImputados? desdeJsonONull(Object? j) =>
      j == null ? null : GastosImputados.desdeJson(j as Map<String, dynamic>);

  final double totalUsd;
  final double ultimos12MesesUsd;
  final int lineas;
  final List<LineaImputada> recientes;
}

class Contacto {
  const Contacto({required this.id, required this.nombre, this.rif, this.telefono});

  factory Contacto.desdeJson(Map<String, dynamic> j) => Contacto(
        id: j['id'] as String,
        nombre: j['nombre'] as String,
        rif: j['rif'] as String?,
        telefono: j['telefono'] as String?,
      );

  final String id;
  final String nombre;
  final String? rif;
  final String? telefono;

  String get titulo => rif == null ? nombre : '$nombre · $rif';
}

class ItemGasto {
  ItemGasto.desdeJson(Map<String, dynamic> j)
      : descripcion = j['descripcion'] as String,
        categoria = CategoriaGasto.desde(j['categoria'] as String),
        cantidad = (j['cantidad'] as num).toDouble(),
        precioUnitario = (j['precioUnitario'] as num).toDouble(),
        alicuotaIva = (j['alicuotaIva'] as num).toDouble(),
        monto = (j['monto'] as num).toDouble(),
        montoUsd = (j['montoUsd'] as num).toDouble(),
        destino = Destino.desde(j['destino'] as String?),
        destinoNombre = j['destinoNombre'] as String?,
        esIgtf = j['esIgtf'] as bool? ?? false;

  final String descripcion;
  final CategoriaGasto categoria;
  final double cantidad;
  final double precioUnitario;
  final double alicuotaIva;
  final double monto;
  final double montoUsd;
  final Destino? destino;
  final String? destinoNombre;
  final bool esIgtf;
}

class Gasto {
  Gasto.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        establecimientoNombre = j['establecimientoNombre'] as String?,
        proveedor = j['proveedor'] == null ? null : Contacto.desdeJson(j['proveedor'] as Map<String, dynamic>),
        numeroDocumento = j['numeroDocumento'] as String?,
        numeroControl = j['numeroControl'] as String?,
        moneda = Moneda.desde(j['moneda'] as String),
        tasaBcv = (j['tasaBcv'] as num?)?.toDouble(),
        total = (j['total'] as num).toDouble(),
        totalUsd = (j['totalUsd'] as num).toDouble(),
        anulado = j['estado'] == 'ANULADO',
        motivoAnulacion = j['motivoAnulacion'] as String?,
        observacion = j['observacion'] as String?,
        items = [for (final i in j['items'] as List<dynamic>) ItemGasto.desdeJson(i as Map<String, dynamic>)],
        baseIgtf = (j['baseIgtf'] as num?)?.toDouble(),
        facturaId = j['facturaId'] as String?,
        facturaTipo = j['facturaTipo'] as String?;

  final String id;
  final DateTime fecha;
  final String? establecimientoNombre;
  final Contacto? proveedor;
  final String? numeroDocumento;
  final String? numeroControl;
  final Moneda moneda;
  final double? tasaBcv;
  final double total;
  final double totalUsd;
  final bool anulado;
  final String? motivoAnulacion;
  final String? observacion;
  final List<ItemGasto> items;
  final double? baseIgtf;
  final String? facturaId;
  final String? facturaTipo;

  bool get facturaEsPdf => facturaTipo == 'application/pdf';

  /// Título legible: proveedor o la primera línea.
  String get titulo => proveedor?.nombre ?? (items.isEmpty ? 'Gasto' : items.first.descripcion);

  List<CategoriaGasto> get categorias => items.map((i) => i.categoria).toSet().toList();
}

/// Qué se vendió: un animal, animales de un lote o huevos.
enum TipoVenta { animal, lote, huevos }

class Venta {
  Venta.desdeJson(Map<String, dynamic> j)
      : eventoId = j['eventoId'] as String? ?? '',
        notaId = j['notaId'] as String?,
        notaNumero = j['notaNumero'] as String?,
        fecha = DateTime.parse(j['fecha'] as String),
        tipo = switch (j['tipo']) { 'LOTE' => TipoVenta.lote, 'HUEVOS' => TipoVenta.huevos, _ => TipoVenta.animal },
        animalId = j['animalId'] as String?,
        loteId = j['loteId'] as String?,
        cantidad = (j['cantidad'] as num? ?? 1).toInt(),
        identificacion = j['identificacion'] as String,
        nombreAnimal = j['nombreAnimal'] as String?,
        establecimientoId = j['establecimientoId'] as String,
        pesoKg = (j['pesoKg'] as num?)?.toDouble(),
        precioUsd = (j['precioUsd'] as num?)?.toDouble(),
        comprador = j['comprador'] as String?,
        guiaMovilizacion = j['guiaMovilizacion'] as String?;

  /// El evento VENTA / VENTA_HUEVOS.
  final String eventoId;

  /// Nota de entrega vigente que la respalda (null si no tiene).
  final String? notaId;
  final String? notaNumero;

  final DateTime fecha;
  final TipoVenta tipo;

  /// Null en ventas de lotes.
  final String? animalId;

  /// Null en ventas de animales.
  final String? loteId;

  /// Cabezas (1 en un animal) o huevos.
  final int cantidad;

  /// Identificación del animal o código del lote.
  final String identificacion;
  final String? nombreAnimal;
  final String establecimientoId;
  final double? pesoKg;
  final double? precioUsd;
  final String? comprador;
  final String? guiaMovilizacion;

  double? get precioPorKg => (precioUsd == null || pesoKg == null || pesoKg == 0) ? null : precioUsd! / pesoKg!;
}

class PeriodoFinanciero {
  PeriodoFinanciero.desdeJson(Map<String, dynamic> j)
      : inicio = DateTime.parse(j['inicio'] as String),
        gastosUsd = (j['gastosUsd'] as num).toDouble(),
        ventasUsd = (j['ventasUsd'] as num).toDouble(),
        balanceUsd = (j['balanceUsd'] as num).toDouble(),
        cabezasVendidas = j['cabezasVendidas'] as int,
        kgVendidos = (j['kgVendidos'] as num).toDouble(),
        ventasSinPrecio = j['ventasSinPrecio'] as int,
        gastosPorCategoria = {
          for (final e in (j['gastosPorCategoria'] as Map<String, dynamic>).entries)
            CategoriaGasto.desde(e.key): (e.value as num).toDouble(),
        },
        alquileresCobradosUsd = (j['alquileresCobradosUsd'] as num? ?? 0).toDouble(),
        alquileresPagadosUsd = (j['alquileresPagadosUsd'] as num? ?? 0).toDouble();

  /// Pagos recibidos y hechos de alquileres: cuentan en el balance.
  final double alquileresCobradosUsd;
  final double alquileresPagadosUsd;

  double get alquileresNetoUsd => alquileresCobradosUsd - alquileresPagadosUsd;

  final DateTime inicio;
  final double gastosUsd;
  final double ventasUsd;
  final double balanceUsd;
  final int cabezasVendidas;
  final double kgVendidos;
  final int ventasSinPrecio;
  final Map<CategoriaGasto, double> gastosPorCategoria;

  bool get tieneMovimiento =>
      gastosUsd != 0 || ventasUsd != 0 || cabezasVendidas > 0 || alquileresCobradosUsd != 0 || alquileresPagadosUsd != 0;
}

class ResumenFinanciero {
  ResumenFinanciero.desdeJson(Map<String, dynamic> j)
      : periodos = [
          for (final p in j['periodos'] as List<dynamic>) PeriodoFinanciero.desdeJson(p as Map<String, dynamic>)
        ],
        gastosPorCategoria = [
          for (final c in j['gastosPorCategoria'] as List<dynamic>)
            (CategoriaGasto.desde((c as Map<String, dynamic>)['categoria'] as String), (c['totalUsd'] as num).toDouble())
        ],
        totalGastosUsd = (j['totalGastosUsd'] as num).toDouble(),
        totalVentasUsd = (j['totalVentasUsd'] as num).toDouble(),
        balanceUsd = (j['balanceUsd'] as num).toDouble();

  final List<PeriodoFinanciero> periodos;
  final List<(CategoriaGasto, double)> gastosPorCategoria;
  final double totalGastosUsd;
  final double totalVentasUsd;
  final double balanceUsd;
}
