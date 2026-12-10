/// Modelos del manejo por lote (espejo de LoteDtos del backend).
library;

import 'package:flutter/material.dart';

import '../../ui/componentes.dart';
import '../economia/modelos.dart' show EconomiaLote;
import '../finanzas/modelos.dart' show GastosImputados;
import '../produccion/modelos.dart';

const especiePorcino = 2;

/// Especies de postura: sus lotes son de postura o de levante.
const especiesPostura = {5, 8};

/// Gallinas, pollos y patos.
bool esAve(int especieId) => especieId >= 5 && especieId <= 8;

/// Días de incubación de referencia: gallina 21, pato 28.
int diasIncubacion(int especieId) => especieId >= 7 ? 28 : 21;

/// "aves" o "cerdos", para los textos.
String nombreAnimales(int especieId, {int cantidad = 2}) =>
    especieId == especiePorcino ? (cantidad == 1 ? 'cerdo' : 'cerdos') : (cantidad == 1 ? 'ave' : 'aves');

enum PropositoLote {
  engorde('ENGORDE', 'Engorde'),
  levante('LEVANTE', 'Levante'),
  postura('POSTURA', 'Postura'),
  reproductoras('REPRODUCTORAS', 'Reproductoras'),
  patio('PATIO', 'Criollas de patio');

  const PropositoLote(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static PropositoLote desde(String c) => values.firstWhere((p) => p.codigo == c);

  static List<PropositoLote> para(int especieId) => !esAve(especieId)
      ? const [engorde, levante]
      : especiesPostura.contains(especieId)
          ? const [postura, levante, reproductoras, patio]
          : const [engorde, levante, reproductoras, patio];

  /// Recoge huevos.
  bool get ponedor => this == postura || this == reproductoras || this == patio;

  /// Lleva gallos y da huevo fértil.
  bool get conGallos => this == reproductoras || this == patio;
}

enum TipoEventoLote {
  ingreso('INGRESO', 'Ingreso', Icons.login_rounded, usuario: false),
  mortalidad('MORTALIDAD', 'Mortalidad', Icons.heart_broken_outlined),
  alimento('ALIMENTO', 'Alimento', Icons.grass_rounded),
  pesada('PESADA', 'Pesada', Icons.monitor_weight_outlined),
  produccionHuevos('PRODUCCION_HUEVOS', 'Huevos', Icons.egg_outlined),
  ventaHuevos('VENTA_HUEVOS', 'Venta de huevos', Icons.storefront_outlined),
  vacunacion('VACUNACION', 'Vacunación', Icons.vaccines_outlined),
  tratamiento('TRATAMIENTO', 'Tratamiento', Icons.medication_outlined),
  venta('VENTA', 'Venta', Icons.sell_outlined),
  descarte('DESCARTE', 'Descarte', Icons.remove_circle_outline),
  observacion('OBSERVACION', 'Observación', Icons.notes_rounded),
  anulacion('ANULACION', 'Anulación', Icons.undo_rounded, usuario: false),
  traslado('TRASLADO', 'Traslado a otra finca', Icons.local_shipping_outlined, usuario: false),
  division('DIVISION', 'Separados a otro lote', Icons.call_split_rounded, usuario: false),
  // Camada destetada de una cerda que entra a este lote (se registra y se anula desde la cerda).
  incorporacion('INCORPORACION', 'Entrada de crías', Icons.add_circle_outline_rounded, usuario: false),
  // Se registran desde el panel de incubaciones.
  incubacion('INCUBACION', 'Puesta a incubar', Icons.egg_alt_outlined, usuario: false),
  eclosion('ECLOSION', 'Nacimiento', Icons.flutter_dash, usuario: false);

  const TipoEventoLote(this.codigo, this.etiqueta, this.icono, {this.usuario = true});
  final String codigo;
  final String etiqueta;
  final IconData icono;

  /// Lo elige el usuario en el formulario (el ingreso y la anulación no).
  final bool usuario;

  static TipoEventoLote desde(String c) => values.firstWhere((t) => t.codigo == c);

  bool get esSalida => this == mortalidad || this == descarte || this == venta || this == division;
  bool get aplicaProducto => this == vacunacion || this == tratamiento;
}

class Lote {
  Lote.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        establecimientoId = j['establecimientoId'] as String? ?? '',
        codigo = j['codigo'] as String,
        especieId = (j['especieId'] as num).toInt(),
        especie = j['especie'] as String? ?? '',
        raza = j['raza'] == null ? null : Raza.desdeJson(j['raza'] as Map<String, dynamic>),
        proposito = PropositoLote.desde(j['proposito'] as String),
        ubicacion = j['ubicacion'] as String?,
        activo = j['estado'] == 'ACTIVO',
        fechaIngreso = DateTime.parse(j['fechaIngreso'] as String),
        fechaCierre = j['fechaCierre'] == null ? null : DateTime.parse(j['fechaCierre'] as String),
        edadDias = (j['edadDias'] as num).toInt(),
        cantidadInicial = (j['cantidadInicial'] as num).toInt(),
        cantidadActual = (j['cantidadActual'] as num).toInt(),
        muertes = (j['muertes'] as num).toInt(),
        mortalidadPct = (j['mortalidadPct'] as num?)?.toDouble(),
        pesoPromedioKg = (j['pesoPromedioKg'] as num?)?.toDouble(),
        retiroCarneHasta = j['retiroCarneHasta'] == null ? null : DateTime.parse(j['retiroCarneHasta'] as String),
        retiroHuevoHasta = j['retiroHuevoHasta'] == null ? null : DateTime.parse(j['retiroHuevoHasta'] as String);

  final String id;
  final String establecimientoId;
  final String codigo;
  final int especieId;
  final String especie;
  final Raza? raza;
  final PropositoLote proposito;
  final String? ubicacion;
  final bool activo;
  final DateTime fechaIngreso;
  final DateTime? fechaCierre;
  final int edadDias;
  final int cantidadInicial;
  final int cantidadActual;
  final int muertes;
  final double? mortalidadPct;
  final double? pesoPromedioKg;
  final DateTime? retiroCarneHasta;

  /// Hasta ese día los huevos no se venden (null = hoy no está en retiro).
  final DateTime? retiroHuevoHasta;

  bool get enRetiro => retiroCarneHasta != null || retiroHuevoHasta != null;

  String get animales => nombreAnimales(especieId, cantidad: cantidadActual);

  /// "Pollo de engorde · Engorde · Galpón 1"
  String get detalle => [especie, proposito.etiqueta, ?ubicacion].join(' · ');
}

/// "36 días" o "5 semanas" según convenga a la especie.
String formatearEdadDias(int dias) {
  if (dias < 7 * 3) return '$dias ${dias == 1 ? 'día' : 'días'}';
  final semanas = dias ~/ 7;
  return '$semanas semanas';
}

class IndicadoresLote {
  IndicadoresLote.desdeJson(Map<String, dynamic> j)
      : mortalidadPct = (j['mortalidadPct'] as num?)?.toDouble(),
        conversion = (j['conversion'] as num?)?.toDouble(),
        gananciaDiariaG = (j['gananciaDiariaG'] as num?)?.toDouble(),
        posturaPct = (j['posturaPct'] as num?)?.toDouble(),
        huevosTotal = (j['huevosTotal'] as num).toInt(),
        huevos7Dias = (j['huevos7Dias'] as num?)?.toInt(),
        alimentoKg = (j['alimentoKg'] as num).toDouble(),
        consumoGDia = (j['consumoGDia'] as num?)?.toDouble(),
        descartes = (j['descartes'] as num).toInt(),
        vendidos = (j['vendidos'] as num).toInt(),
        kgVendidos = (j['kgVendidos'] as num).toDouble(),
        huevosVendidos = (j['huevosVendidos'] as num? ?? 0).toInt(),
        huevosEnExistencia = (j['huevosEnExistencia'] as num? ?? 0).toInt(),
        huevosEnRetiro = (j['huevosEnRetiro'] as num? ?? 0).toInt(),
        separados = (j['separados'] as num? ?? 0).toInt(),
        machos = (j['machos'] as num?)?.toInt(),
        hembras = (j['hembras'] as num?)?.toInt(),
        huevosIncubables = (j['huevosIncubables'] as num? ?? 0).toInt(),
        nacimientoPct = (j['nacimientoPct'] as num?)?.toDouble();

  final double? mortalidadPct;
  final double? conversion;
  final double? gananciaDiariaG;
  final double? posturaPct;
  final int huevosTotal;
  final int? huevos7Dias;
  final double alimentoKg;
  final double? consumoGDia;
  final int descartes;
  final int vendidos;
  final double kgVendidos;
  final int huevosVendidos;

  /// Aptos para la venta: recogidos fuera del retiro − rotos − vendidos.
  final int huevosEnExistencia;

  /// Recogidos durante un retiro de huevo: se descartan.
  final int huevosEnRetiro;

  /// Pasaron a otro lote al partirlo.
  final int separados;

  /// Gallos y hembras (null si el lote no es de reproductoras ni de patio).
  final int? machos;
  final int? hembras;

  /// Apartados para incubar que todavía no se pusieron.
  final int huevosIncubables;

  /// Nacidos ÷ huevos puestos de las incubaciones que ya nacieron.
  final double? nacimientoPct;
}

/// Una puesta a incubar y su nacimiento.
class Incubacion {
  Incubacion.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        clueca = j['metodo'] == 'CLUECA',
        huevos = (j['huevos'] as num).toInt(),
        comprados = j['comprados'] as bool? ?? false,
        eclosionProbable = j['eclosionProbable'] == null ? null : DateTime.parse(j['eclosionProbable'] as String),
        fechaEclosion = j['fechaEclosion'] == null ? null : DateTime.parse(j['fechaEclosion'] as String),
        nacidos = (j['nacidos'] as num?)?.toInt(),
        infertiles = (j['infertiles'] as num?)?.toInt(),
        nacimientoPct = (j['nacimientoPct'] as num?)?.toDouble(),
        fertilidadPct = (j['fertilidadPct'] as num?)?.toDouble(),
        loteId = j['loteId'] as String?,
        loteCodigo = j['loteCodigo'] as String?,
        vendidos = j['vendidos'] as bool? ?? false;

  final String id;
  final DateTime fecha;
  final bool clueca;
  final int huevos;
  final bool comprados;
  final DateTime? eclosionProbable;
  final DateTime? fechaEclosion;
  final int? nacidos;
  final int? infertiles;
  final double? nacimientoPct;
  final double? fertilidadPct;
  final String? loteId;
  final String? loteCodigo;
  final bool vendidos;

  bool get enCurso => nacidos == null;

  /// Días que faltan para la fecha probable (negativo = ya pasó).
  int? faltan(DateTime hoy) => eclosionProbable?.difference(DateTime(hoy.year, hoy.month, hoy.day)).inDays;
}

class EventoLote {
  EventoLote.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        tipo = TipoEventoLote.desde(j['tipo'] as String),
        cantidad = (j['cantidad'] as num?)?.toInt(),
        kg = (j['kg'] as num?)?.toDouble(),
        datos = (j['datos'] as Map<String, dynamic>?) ?? const {},
        observacion = j['observacion'] as String?,
        anulado = j['anulado'] as bool? ?? false;

  final String id;
  final DateTime fecha;
  final TipoEventoLote tipo;
  final int? cantidad;
  final double? kg;
  final Map<String, dynamic> datos;
  final String? observacion;
  final bool anulado;

  /// Resumen en una línea para el historial.
  String resumen(int especieId) {
    String n(int c) => '${formatearEntero(c)} ${nombreAnimales(especieId, cantidad: c)}';
    final partes = <String>[
      switch (tipo) {
        TipoEventoLote.ingreso || TipoEventoLote.incorporacion => n(cantidad ?? 0),
        TipoEventoLote.mortalidad || TipoEventoLote.descarte => n(cantidad ?? 0),
        TipoEventoLote.venta => n(cantidad ?? 0),
        TipoEventoLote.produccionHuevos || TipoEventoLote.ventaHuevos => '${formatearEntero(cantidad ?? 0)} huevos',
        TipoEventoLote.pesada => 'Promedio ${formatearKg(kg ?? 0)}',
        TipoEventoLote.alimento => '${formatearNumero(kg ?? 0)} kg',
        TipoEventoLote.vacunacion || TipoEventoLote.tratamiento => datos['producto']?.toString() ?? '',
        TipoEventoLote.traslado => 'De ${datos['fincaOrigen'] ?? '?'} a ${datos['fincaDestino'] ?? '?'}',
        TipoEventoLote.division => '${n(cantidad ?? 0)} al lote ${datos['codigoNuevo'] ?? '?'}',
        TipoEventoLote.incubacion =>
          '${formatearEntero(cantidad ?? 0)} huevos · ${datos['metodo'] == 'CLUECA' ? 'bajo clueca' : 'incubadora'}',
        TipoEventoLote.eclosion => '${formatearEntero(cantidad ?? 0)} nacidos',
        _ => '',
      },
      if (tipo == TipoEventoLote.division && datos['fincaDestino'] != null) 'en ${datos['fincaDestino']}',
      if (tipo == TipoEventoLote.division && datos['guiaMovilizacion'] != null) 'guía ${datos['guiaMovilizacion']}',
      if (tipo == TipoEventoLote.ingreso && datos['origenCodigo'] != null) 'separados del lote ${datos['origenCodigo']}',
      if (tipo == TipoEventoLote.ingreso && datos['fincaOrigen'] != null) 'desde ${datos['fincaOrigen']}',
      if ((tipo == TipoEventoLote.ingreso || tipo == TipoEventoLote.incorporacion) && datos['madre'] != null)
        'camada de la cerda ${datos['madre']}',
      if ((tipo == TipoEventoLote.ingreso || tipo == TipoEventoLote.incorporacion) && kg != null)
        'promedio ${formatearKg(kg!)}',
      if (tipo == TipoEventoLote.venta && kg != null) '${formatearNumero(kg!)} kg',
      if ((tipo == TipoEventoLote.venta || tipo == TipoEventoLote.ventaHuevos) && datos['precioUsd'] != null)
        'USD ${datos['precioUsd']}',
      if (tipo == TipoEventoLote.ventaHuevos && datos['comprador'] != null) datos['comprador'].toString(),
      if (tipo == TipoEventoLote.incubacion && datos['comprados'] == true) 'huevos comprados',
      if (tipo == TipoEventoLote.eclosion && datos['infertiles'] != null) '${datos['infertiles']} infértiles',
      if (tipo == TipoEventoLote.eclosion && datos['loteCodigo'] != null)
        datos['precioUsd'] != null ? 'vendidos (lote ${datos['loteCodigo']})' : 'al lote ${datos['loteCodigo']}',
      if ((tipo == TipoEventoLote.ingreso || tipo == TipoEventoLote.incorporacion) && datos['reproductoras'] != null)
        'nacidos en el lote ${datos['reproductoras']}',
      if (datos['machos'] != null && datos['machos'] != 0) '${datos['machos']} gallos',
      if (tipo == TipoEventoLote.produccionHuevos && datos['incubables'] != null)
        '${datos['incubables']} para incubar',
      if (tipo == TipoEventoLote.pesada && cantidad != null) 'muestra de $cantidad',
      if (tipo == TipoEventoLote.mortalidad && datos['causa'] != null) datos['causa'].toString(),
      if (tipo == TipoEventoLote.descarte && datos['motivo'] != null) datos['motivo'].toString(),
      if (tipo == TipoEventoLote.alimento && datos['alimento'] != null) datos['alimento'].toString(),
      if (tipo == TipoEventoLote.produccionHuevos && datos['rotos'] != null) '${datos['rotos']} rotos',
      if (tipo == TipoEventoLote.traslado && datos['ubicacion'] != null) datos['ubicacion'].toString(),
      if (tipo == TipoEventoLote.traslado && datos['guiaMovilizacion'] != null) 'guía ${datos['guiaMovilizacion']}',
      if (tipo == TipoEventoLote.anulacion && datos['motivo'] != null) datos['motivo'].toString(),
    ];
    return partes.where((p) => p.isNotEmpty).join(' · ');
  }
}

class LoteDetalle {
  LoteDetalle.desdeJson(Map<String, dynamic> j)
      : lote = Lote.desdeJson(j['lote'] as Map<String, dynamic>),
        indicadores = IndicadoresLote.desdeJson(j['indicadores'] as Map<String, dynamic>),
        eventos = [for (final e in j['eventos'] as List<dynamic>) EventoLote.desdeJson(e as Map<String, dynamic>)],
        incubaciones = [
          for (final i in j['incubaciones'] as List<dynamic>? ?? const []) Incubacion.desdeJson(i as Map<String, dynamic>)
        ],
        gastos = GastosImputados.desdeJsonONull(j['gastos']),
        economia = EconomiaLote.desdeJsonONull(j['economia']);

  final Lote lote;
  final IndicadoresLote indicadores;
  final List<EventoLote> eventos;

  /// Puestas a incubar, la más reciente primero.
  final List<Incubacion> incubaciones;

  /// Lo imputado en finanzas; null si el usuario no gestiona.
  final GastosImputados? gastos;

  /// Costo y resultado; null si el usuario no gestiona.
  final EconomiaLote? economia;
}

String formatearEntero(int n) => formatearNumero(n, decimales: 0);

/// Pesos chicos en gramos (pollitos), el resto en kg.
String formatearKg(double kg) => kg < 1 ? '${formatearNumero(kg * 1000, decimales: 0)} g' : '${formatearNumero(kg, decimales: 2)} kg';
