import '../produccion/modelos.dart';

double? _n(Object? v) => (v as num?)?.toDouble();

enum OrigenValor {
  estimado('ESTIMADO'),
  venta('VENTA'),
  muerte('MUERTE'),
  sinDatos('SIN_DATOS');

  const OrigenValor(this.codigo);
  final String codigo;

  static OrigenValor desde(String c) => values.firstWhere((o) => o.codigo == c);
}

class Rubro {
  const Rubro(this.etiqueta, this.usd);
  factory Rubro.desdeJson(Map<String, dynamic> j) => Rubro(j['etiqueta'] as String, _n(j['usd'])!);
  final String etiqueta;
  final double usd;
}

/// Costo y resultado de un lote (viene dentro de la ficha del lote; solo ADMIN/GERENTE).
class EconomiaLote {
  EconomiaLote.desdeJson(Map<String, dynamic> j)
      : compraUsd = _n(j['compraUsd'])!,
        gastosUsd = _n(j['gastosUsd'])!,
        gastosPorCategoria = [
          for (final r in j['gastosPorCategoria'] as List<dynamic>) Rubro.desdeJson(r as Map<String, dynamic>)
        ],
        sanidadUsd = _n(j['sanidadUsd'])!,
        costoTotalUsd = _n(j['costoTotalUsd'])!,
        costoPorAnimalUsd = _n(j['costoPorAnimalUsd']),
        costoKgUsd = _n(j['costoKgUsd']),
        ventasUsd = _n(j['ventasUsd'])!,
        ventasHuevosUsd = _n(j['ventasHuevosUsd']) ?? 0,
        costoPorHuevoUsd = _n(j['costoPorHuevoUsd']),
        precioHuevoUsd = _n(j['precioHuevoUsd']),
        precioKgUsd = _n(j['precioKgUsd']),
        valorEnPieUsd = _n(j['valorEnPieUsd']),
        resultadoUsd = _n(j['resultadoUsd']),
        avisos = [for (final a in j['avisos'] as List<dynamic>) a as String];

  static EconomiaLote? desdeJsonONull(Object? j) =>
      j == null ? null : EconomiaLote.desdeJson(j as Map<String, dynamic>);

  final double compraUsd;
  final double gastosUsd;
  final List<Rubro> gastosPorCategoria;
  final double sanidadUsd;
  final double costoTotalUsd;
  final double? costoPorAnimalUsd;
  final double? costoKgUsd;
  final double ventasUsd;
  final double ventasHuevosUsd;
  final double? costoPorHuevoUsd;
  final double? precioHuevoUsd;
  final double? precioKgUsd;

  /// 0 si el lote cerró; null si falta la pesada o el precio del kilo.
  final double? valorEnPieUsd;
  final double? resultadoUsd;
  final List<String> avisos;
}

class EconomiaAnimal {
  const EconomiaAnimal({
    required this.animal,
    required this.estado,
    required this.diasEnFinca,
    required this.sanidadUsd,
    required this.gastosFincaUsd,
    required this.gastosPorCategoria,
    required this.costoTotalUsd,
    required this.origenValor,
    required this.avisos,
    this.categoria,
    this.costoInicialUsd,
    this.costoDiaUsd,
    this.pesoKg,
    this.precioKgUsd,
    this.valorUsd,
    this.gananciaUsd,
  });

  factory EconomiaAnimal.desdeJson(Map<String, dynamic> j) => EconomiaAnimal(
        animal: AnimalRef.desdeJson(j['animal'] as Map<String, dynamic>),
        categoria: j['categoria'] as String?,
        estado: EstadoAnimal.desde(j['estado'] as String),
        diasEnFinca: j['diasEnFinca'] as int,
        costoInicialUsd: _n(j['costoInicialUsd']),
        sanidadUsd: _n(j['sanidadUsd'])!,
        gastosFincaUsd: _n(j['gastosFincaUsd'])!,
        gastosPorCategoria: [
          for (final r in j['gastosPorCategoria'] as List<dynamic>) Rubro.desdeJson(r as Map<String, dynamic>),
        ],
        costoTotalUsd: _n(j['costoTotalUsd'])!,
        costoDiaUsd: _n(j['costoDiaUsd']),
        pesoKg: _n(j['pesoKg']),
        precioKgUsd: _n(j['precioKgUsd']),
        origenValor: OrigenValor.desde(j['origenValor'] as String),
        valorUsd: _n(j['valorUsd']),
        gananciaUsd: _n(j['gananciaUsd']),
        avisos: [for (final a in j['avisos'] as List<dynamic>) a as String],
      );

  final AnimalRef animal;
  final String? categoria;
  final EstadoAnimal estado;
  final int diasEnFinca;
  final double? costoInicialUsd;
  final double sanidadUsd;
  final double gastosFincaUsd;
  final List<Rubro> gastosPorCategoria;
  final double costoTotalUsd;
  final double? costoDiaUsd;
  final double? pesoKg;
  final double? precioKgUsd;
  final OrigenValor origenValor;
  final double? valorUsd;
  final double? gananciaUsd;
  final List<String> avisos;

  bool get faltaCostoInicial => avisos.any((a) => a.contains('precio de compra') || a.contains('valor de inventario'));
  bool get faltaPrecioKilo => avisos.any((a) => a.contains('precio del kilo'));
}

class Totales {
  const Totales(this.animales, this.costoUsd, this.valorUsd, this.gananciaUsd, this.incompletos);
  factory Totales.desdeJson(Map<String, dynamic> j) => Totales(j['animales'] as int, _n(j['costoUsd'])!,
      _n(j['valorUsd'])!, _n(j['gananciaUsd'])!, j['incompletos'] as int? ?? 0);
  final int animales;
  final double costoUsd;
  final double valorUsd;
  final double gananciaUsd;
  final int incompletos;
}

class PrecioKg {
  const PrecioKg(this.categoria, this.etiqueta, this.usdKg);
  factory PrecioKg.desdeJson(Map<String, dynamic> j) =>
      PrecioKg(j['categoria'] as String, j['etiqueta'] as String, _n(j['usdKg']));
  final String categoria;
  final String etiqueta;
  final double? usdKg;
}

class EconomiaHato {
  const EconomiaHato(this.activos, this.cerrados, this.gastosSinRepartirUsd, this.precios, this.animales);
  factory EconomiaHato.desdeJson(Map<String, dynamic> j) => EconomiaHato(
        Totales.desdeJson(j['activos'] as Map<String, dynamic>),
        Totales.desdeJson(j['cerrados'] as Map<String, dynamic>),
        _n(j['gastosSinRepartirUsd'])!,
        [for (final p in j['precios'] as List<dynamic>) PrecioKg.desdeJson(p as Map<String, dynamic>)],
        [for (final a in j['animales'] as List<dynamic>) EconomiaAnimal.desdeJson(a as Map<String, dynamic>)],
      );
  final Totales activos;
  final Totales cerrados;
  final double gastosSinRepartirUsd;
  final List<PrecioKg> precios;
  final List<EconomiaAnimal> animales;
}
