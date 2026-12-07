/// Modelos de potreros, agua y pastoreo (espejo de RecursosDtos del backend).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../ui/componentes.dart';

enum EstadoPotrero {
  ocupado('OCUPADO', 'Ocupado', Icons.pets_rounded),
  descanso('DESCANSO', 'En descanso', Icons.hourglass_bottom_rounded),
  listo('LISTO', 'Listo', Icons.check_circle_outline_rounded),
  sinUso('SIN_USO', 'Sin pastoreo', Icons.grass_rounded),
  baja('BAJA', 'De baja', Icons.block_rounded);

  const EstadoPotrero(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static EstadoPotrero desde(String c) => values.firstWhere((e) => e.codigo == c);

  /// Se puede meter un rodeo sin esperar (listo o nunca usado).
  bool get disponible => this == listo || this == sinUso;
}

enum TipoFuente {
  pozo('POZO', 'Pozo'),
  jaguey('JAGUEY', 'Jagüey'),
  laguna('LAGUNA', 'Laguna'),
  rio('RIO', 'Río'),
  quebrada('QUEBRADA', 'Quebrada'),
  manantial('MANANTIAL', 'Manantial'),
  tanque('TANQUE', 'Tanque'),
  bebedero('BEBEDERO', 'Bebedero');

  const TipoFuente(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static TipoFuente desde(String c) => values.firstWhere((e) => e.codigo == c);
}

enum EstadoFuente {
  operativa('OPERATIVA', 'Operativa'),
  baja('BAJA', 'Nivel bajo'),
  seca('SECA', 'Seca'),
  danada('DANADA', 'Dañada');

  const EstadoFuente(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoFuente desde(String c) => values.firstWhere((e) => e.codigo == c);

  bool get problema => this != operativa;
}

double? _num(Object? v) => (v as num?)?.toDouble();
DateTime? _fecha(Object? v) => v == null ? null : DateTime.parse(v as String);

class Ocupante {
  Ocupante.desdeJson(Map<String, dynamic> j)
      : registroId = j['registroId'] as String,
        rodeoId = j['rodeoId'] as String?,
        loteId = j['loteId'] as String?,
        rodeo = j['rodeo'] as String,
        desde = DateTime.parse(j['desde'] as String),
        cabezas = (j['cabezas'] as num).toInt(),
        ua = _num(j['ua']) ?? 0;

  final String registroId;

  /// Un rodeo o un lote (uno de los dos).
  final String? rodeoId;
  final String? loteId;

  /// Nombre del rodeo o "Lote C-1".
  final String rodeo;
  final DateTime desde;
  final int cabezas;
  final double ua;
}

class Potrero {
  Potrero.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        vertices = j['vertices'] == null
            ? null
            : [
                for (final v in j['vertices'] as List<dynamic>)
                  LatLng(((v as List<dynamic>)[0] as num).toDouble(), (v[1] as num).toDouble()),
              ],
        centro = j['centroLat'] == null ? null : LatLng(_num(j['centroLat'])!, _num(j['centroLng'])!),
        superficieHa = _num(j['superficieHa']),
        pasto = j['pasto'] as String?,
        descansoObjetivoDias = (j['descansoObjetivoDias'] as num).toInt(),
        activo = j['activo'] as bool,
        observacion = j['observacion'] as String?,
        estado = EstadoPotrero.desde(j['estado'] as String),
        diasOcupacion = (j['diasOcupacion'] as num?)?.toInt(),
        diasDescanso = (j['diasDescanso'] as num?)?.toInt(),
        listoEl = _fecha(j['listoEl']),
        cargaUaHa = _num(j['cargaUaHa']),
        ocupantes = [for (final o in j['ocupantes'] as List<dynamic>) Ocupante.desdeJson(o as Map<String, dynamic>)],
        superpuestoCon = [for (final n in (j['superpuestoCon'] as List<dynamic>?) ?? const []) n as String];

  final String id;
  final String nombre;
  final List<LatLng>? vertices;
  final LatLng? centro;
  final double? superficieHa;
  final String? pasto;
  final int descansoObjetivoDias;
  final bool activo;
  final String? observacion;
  final EstadoPotrero estado;
  final int? diasOcupacion;
  final int? diasDescanso;
  final DateTime? listoEl;
  final double? cargaUaHa;
  final List<Ocupante> ocupantes;

  /// Potreros cuyo dibujo pisa a este (alguno está mal dibujado).
  final List<String> superpuestoCon;

  bool get tieneMapa => vertices != null && vertices!.length >= 3;

  String? get avisoSuperposicion =>
      superpuestoCon.isEmpty ? null : 'El dibujo se superpone con ${superpuestoCon.join(', ')}';

  /// "Ocupado hace 12 días por Vacas paridas", "Descansa 10 de 28 días"...
  String get situacion => switch (estado) {
        EstadoPotrero.ocupado =>
          '${_dias(diasOcupacion ?? 0)} con ${ocupantes.map((o) => o.rodeo).join(', ')}',
        EstadoPotrero.descanso =>
          'Descansa ${diasDescanso ?? 0} de $descansoObjetivoDias días · listo el ${formatearFecha(listoEl!)}',
        EstadoPotrero.listo => 'Descansó ${_dias(diasDescanso ?? 0)}',
        EstadoPotrero.sinUso => 'Sin pastoreo registrado',
        EstadoPotrero.baja => 'Dado de baja',
      };

  /// "12,5 ha · Brachiaria"
  String get detalle => [
        if (superficieHa != null) '${formatearNumero(superficieHa!, decimales: superficieHa! < 10 ? 2 : 1)} ha',
        ?pasto,
      ].join(' · ');
}

String _dias(int d) => d == 1 ? '1 día' : '$d días';

/// Lo que se mueve entre potreros: un rodeo o un lote (cerdos, aves, patos).
sealed class GrupoPastoreo {
  String get id;

  /// "Vacas paridas" o "Lote C-1".
  String get nombre;

  /// "40 cabezas" / "20 cerdos (Porcino)".
  String get detalle;
  int get cabezas;
  String? get potreroId;
  DateTime? get desde;
}

class RodeoUbicacion implements GrupoPastoreo {
  RodeoUbicacion.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        cabezas = (j['cabezas'] as num).toInt(),
        ua = _num(j['ua']) ?? 0,
        potreroId = j['potreroId'] as String?,
        registroId = j['registroId'] as String?,
        desde = _fecha(j['desde']);

  @override
  final String id;
  @override
  final String nombre;
  @override
  final int cabezas;
  final double ua;
  @override
  final String? potreroId;
  final String? registroId;
  @override
  final DateTime? desde;

  @override
  String get detalle => '$cabezas cabezas';
}

class LoteUbicacion implements GrupoPastoreo {
  LoteUbicacion.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        codigo = j['codigo'] as String,
        especie = j['especie'] as String,
        cabezas = (j['cabezas'] as num).toInt(),
        ua = _num(j['ua']) ?? 0,
        potreroId = j['potreroId'] as String?,
        registroId = j['registroId'] as String?,
        desde = _fecha(j['desde']);

  @override
  final String id;
  final String codigo;
  final String especie;
  @override
  final int cabezas;
  final double ua;
  @override
  final String? potreroId;
  final String? registroId;
  @override
  final DateTime? desde;

  @override
  String get nombre => 'Lote $codigo';

  @override
  String get detalle => '$cabezas animales · $especie';
}

class FuenteAgua {
  FuenteAgua.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        tipo = TipoFuente.desde(j['tipo'] as String),
        potreroId = j['potreroId'] as String?,
        punto = j['latitud'] == null ? null : LatLng(_num(j['latitud'])!, _num(j['longitud'])!),
        capacidadLitros = (j['capacidadLitros'] as num?)?.toInt(),
        estado = EstadoFuente.desde(j['estado'] as String),
        estadoDesde = DateTime.parse(j['estadoDesde'] as String),
        observacion = j['observacion'] as String?;

  final String id;
  final String nombre;
  final TipoFuente tipo;
  final String? potreroId;
  final LatLng? punto;
  final int? capacidadLitros;
  final EstadoFuente estado;
  final DateTime estadoDesde;
  final String? observacion;
}

/// Un tramo del historial de una fuente; [hasta] null = sigue así.
class TramoEstadoAgua {
  TramoEstadoAgua.desdeJson(Map<String, dynamic> j)
      : estado = EstadoFuente.desde(j['estado'] as String),
        desde = DateTime.parse(j['desde'] as String),
        hasta = _fecha(j['hasta']),
        dias = (j['dias'] as num).toInt(),
        observacion = j['observacion'] as String?;

  final EstadoFuente estado;
  final DateTime desde;
  final DateTime? hasta;
  final int dias;
  final String? observacion;
}

class HistorialFuente {
  HistorialFuente.desdeJson(Map<String, dynamic> j)
      : fuente = FuenteAgua.desdeJson(j['fuente'] as Map<String, dynamic>),
        tramos = [for (final t in j['tramos'] as List<dynamic>) TramoEstadoAgua.desdeJson(t as Map<String, dynamic>)],
        diasUltimoAnio = {
          for (final e in (j['diasUltimoAnio'] as Map<String, dynamic>).entries)
            EstadoFuente.desde(e.key): (e.value as num).toInt(),
        };

  final FuenteAgua fuente;

  /// Lo más nuevo primero.
  final List<TramoEstadoAgua> tramos;

  /// Días de los últimos 365 en cada estado (los que no aparecen, 0).
  final Map<EstadoFuente, int> diasUltimoAnio;
}

class PanelPastoreo {
  PanelPastoreo.desdeJson(Map<String, dynamic> j)
      : centro = j['centroLat'] == null ? null : LatLng(_num(j['centroLat'])!, _num(j['centroLng'])!),
        superficieTotalHa = _num(j['superficieTotalHa']) ?? 0,
        ocupados = (j['ocupados'] as num).toInt(),
        listos = (j['listos'] as num).toInt(),
        enDescanso = (j['enDescanso'] as num).toInt(),
        potreros = [for (final p in j['potreros'] as List<dynamic>) Potrero.desdeJson(p as Map<String, dynamic>)],
        rodeos = [for (final r in j['rodeos'] as List<dynamic>) RodeoUbicacion.desdeJson(r as Map<String, dynamic>)],
        lotes = [
          for (final l in (j['lotes'] as List<dynamic>?) ?? const []) LoteUbicacion.desdeJson(l as Map<String, dynamic>),
        ],
        fuentes = [for (final f in j['fuentes'] as List<dynamic>) FuenteAgua.desdeJson(f as Map<String, dynamic>)];

  final LatLng? centro;
  final double superficieTotalHa;
  final int ocupados;
  final int listos;
  final int enDescanso;
  final List<Potrero> potreros;
  final List<RodeoUbicacion> rodeos;
  final List<LoteUbicacion> lotes;
  final List<FuenteAgua> fuentes;

  /// Todo lo que se puede mover entre potreros: rodeos y después lotes.
  List<GrupoPastoreo> get grupos => [...rodeos, ...lotes];

  List<Potrero> get activos => potreros.where((p) => p.activo).toList();

  Potrero? potrero(String? id) => id == null ? null : potreros.where((p) => p.id == id).firstOrNull;
}

class RegistroPastoreo {
  RegistroPastoreo.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        rodeoId = j['rodeoId'] as String?,
        loteId = j['loteId'] as String?,
        rodeo = j['rodeo'] as String,
        entrada = DateTime.parse(j['entrada'] as String),
        salida = _fecha(j['salida']),
        dias = (j['dias'] as num).toInt(),
        cabezas = (j['cabezas'] as num).toInt(),
        observacion = j['observacion'] as String?,
        anulado = j['anulado'] as bool,
        motivoAnulacion = j['motivoAnulacion'] as String?;

  final String id;
  final String? rodeoId;
  final String? loteId;

  /// Nombre del rodeo o "Lote C-1".
  final String rodeo;
  final DateTime entrada;
  final DateTime? salida;
  final int dias;
  final int cabezas;
  final String? observacion;
  final bool anulado;
  final String? motivoAnulacion;
}

class PotreroDetalle {
  PotreroDetalle.desdeJson(Map<String, dynamic> j)
      : potrero = Potrero.desdeJson(j['potrero'] as Map<String, dynamic>),
        historial = [
          for (final r in j['historial'] as List<dynamic>) RegistroPastoreo.desdeJson(r as Map<String, dynamic>),
        ],
        fuentes = [for (final f in j['fuentes'] as List<dynamic>) FuenteAgua.desdeJson(f as Map<String, dynamic>)],
        promedioOcupacionDias = (j['promedioOcupacionDias'] as num?)?.toInt(),
        promedioDescansoDias = (j['promedioDescansoDias'] as num?)?.toInt();

  final Potrero potrero;
  final List<RegistroPastoreo> historial;
  final List<FuenteAgua> fuentes;
  final int? promedioOcupacionDias;
  final int? promedioDescansoDias;
}

/// Superficie aproximada de un polígono en hectáreas (vista previa al dibujar;
/// la superficie que vale es la que calcula el servidor con PostGIS).
double hectareasAproximadas(List<LatLng> puntos) {
  if (puntos.length < 3) return 0;
  const radio = 6378137.0;
  final lat0 = puntos.map((p) => p.latitude).reduce((a, b) => a + b) / puntos.length;
  final cosLat = math.cos(lat0 * _gradARad);
  // Proyección equirectangular local + fórmula del zapato: error < 0,5 % en un potrero.
  var suma = 0.0;
  for (var i = 0; i < puntos.length; i++) {
    final a = puntos[i];
    final b = puntos[(i + 1) % puntos.length];
    final ax = a.longitude * _gradARad * radio * cosLat;
    final ay = a.latitude * _gradARad * radio;
    final bx = b.longitude * _gradARad * radio * cosLat;
    final by = b.latitude * _gradARad * radio;
    suma += ax * by - bx * ay;
  }
  return suma.abs() / 2 / 10000;
}

const _gradARad = math.pi / 180;

/// ¿El punto está dentro del polígono? (rayo horizontal; para tocar un potrero en el mapa).
bool puntoEnPoligono(LatLng p, List<LatLng> poligono) {
  var dentro = false;
  for (var i = 0, j = poligono.length - 1; i < poligono.length; j = i++) {
    final a = poligono[i];
    final b = poligono[j];
    if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
        p.longitude < (b.longitude - a.longitude) * (p.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude) {
      dentro = !dentro;
    }
  }
  return dentro;
}
