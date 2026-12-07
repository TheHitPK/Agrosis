/// Lectura de potreros dibujados en otra herramienta (Google Earth, QGIS, un
/// GPS): KML, KMZ o GeoJSON. Solo toma el borde exterior de cada polígono.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:latlong2/latlong.dart';

/// Un polígono leído del archivo, con su nombre si lo trae.
class PoligonoImportado {
  const PoligonoImportado(this.nombre, this.puntos);

  final String? nombre;
  final List<LatLng> puntos;
}

/// Lo que acepta el servidor por potrero.
const maxVerticesPotrero = 500;

/// Lee los polígonos de un archivo KML, KMZ o GeoJSON. Lanza [FormatException]
/// con un mensaje para mostrar si no se entiende o no trae polígonos.
List<PoligonoImportado> leerPoligonos(String nombreArchivo, Uint8List bytes) {
  final ext = nombreArchivo.toLowerCase().split('.').last;
  final List<PoligonoImportado> leidos;
  if (ext == 'kmz') {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('El archivo KMZ está dañado');
    }
    final kml = zip.files.where((f) => f.isFile && f.name.toLowerCase().endsWith('.kml')).firstOrNull;
    if (kml == null) throw const FormatException('El KMZ no trae ningún KML adentro');
    leidos = _leerKml(utf8.decode(kml.content, allowMalformed: true));
  } else {
    final texto = utf8.decode(bytes, allowMalformed: true).trimLeft();
    leidos = texto.startsWith('{') ? _leerGeoJson(texto) : _leerKml(texto);
  }
  final validos = [
    for (final p in leidos)
      if (p.puntos.length >= 3) PoligonoImportado(p.nombre, reducirVertices(p.puntos)),
  ];
  if (validos.isEmpty) throw const FormatException('El archivo no trae ningún polígono');
  return validos;
}

// ---------------------------------------------------------------------------- KML

final _placemark = RegExp(r'<Placemark\b[\s\S]*?</Placemark>', caseSensitive: false);
final _nombre = RegExp(r'<name>\s*(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?\s*</name>', caseSensitive: false);
final _borde = RegExp(
    r'<(?:outerBoundaryIs|LineString)\b[\s\S]*?<coordinates>([\s\S]*?)</coordinates>',
    caseSensitive: false);

List<PoligonoImportado> _leerKml(String kml) {
  if (!kml.contains('<coordinates')) {
    throw const FormatException('No es un KML ni un GeoJSON');
  }
  final marcas = _placemark.allMatches(kml).map((m) => m.group(0)!).toList();
  final bloques = marcas.isEmpty ? [kml] : marcas;
  return [
    for (final b in bloques)
      for (final c in _borde.allMatches(b))
        PoligonoImportado(
          marcas.isEmpty ? null : _texto(_nombre.firstMatch(b)?.group(1)),
          _coordenadasKml(c.group(1)!),
        ),
  ];
}

/// "lng,lat[,alt] lng,lat[,alt] ..."
List<LatLng> _coordenadasKml(String texto) {
  final puntos = <LatLng>[];
  for (final tupla in texto.trim().split(RegExp(r'\s+'))) {
    final partes = tupla.split(',');
    if (partes.length < 2) continue;
    final lng = double.tryParse(partes[0]);
    final lat = double.tryParse(partes[1]);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
      throw FormatException('Coordenada no válida: $tupla');
    }
    puntos.add(LatLng(lat, lng));
  }
  return _sinCierre(puntos);
}

String? _texto(String? s) {
  final t = s
      ?.replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();
  return t == null || t.isEmpty ? null : t;
}

// ---------------------------------------------------------------------------- GeoJSON

List<PoligonoImportado> _leerGeoJson(String texto) {
  final Object? json;
  try {
    json = jsonDecode(texto);
  } on FormatException {
    throw const FormatException('El GeoJSON está mal formado');
  }
  final salida = <PoligonoImportado>[];

  void geometria(Object? g, String? nombre) {
    if (g is! Map) return;
    final coords = g['coordinates'];
    switch (g['type']) {
      case 'Polygon':
        if (coords is List && coords.isNotEmpty) salida.add(PoligonoImportado(nombre, _anillo(coords.first)));
      case 'MultiPolygon':
        if (coords is List) {
          for (final poli in coords) {
            if (poli is List && poli.isNotEmpty) salida.add(PoligonoImportado(nombre, _anillo(poli.first)));
          }
        }
      case 'GeometryCollection':
        for (final h in (g['geometries'] as List? ?? const [])) {
          geometria(h, nombre);
        }
    }
  }

  void objeto(Object? o) {
    if (o is! Map) return;
    switch (o['type']) {
      case 'FeatureCollection':
        for (final f in (o['features'] as List? ?? const [])) {
          objeto(f);
        }
      case 'Feature':
        final props = o['properties'];
        final nombre = props is Map ? (props['name'] ?? props['nombre'] ?? props['Name'] ?? props['NOMBRE']) : null;
        geometria(o['geometry'], nombre?.toString().trim());
      default:
        geometria(o, null);
    }
  }

  objeto(json);
  return salida;
}

/// [[lng, lat], ...]
List<LatLng> _anillo(Object? anillo) {
  if (anillo is! List) return const [];
  final puntos = <LatLng>[];
  for (final p in anillo) {
    if (p is! List || p.length < 2 || p[0] is! num || p[1] is! num) {
      throw const FormatException('Coordenada no válida en el GeoJSON');
    }
    final lng = (p[0] as num).toDouble();
    final lat = (p[1] as num).toDouble();
    if (lat.abs() > 90 || lng.abs() > 180) throw FormatException('Coordenada fuera de rango: $lng, $lat');
    puntos.add(LatLng(lat, lng));
  }
  return _sinCierre(puntos);
}

// ---------------------------------------------------------------------------- comunes

/// El archivo repite el primer punto al final; el servidor no lo quiere.
List<LatLng> _sinCierre(List<LatLng> puntos) =>
    puntos.length > 1 && puntos.first == puntos.last ? puntos.sublist(0, puntos.length - 1) : puntos;

/// Un recorrido de GPS puede traer miles de puntos: se dejan [maxVerticesPotrero]
/// repartidos a lo largo del borde.
List<LatLng> reducirVertices(List<LatLng> puntos) {
  if (puntos.length <= maxVerticesPotrero) return puntos;
  final paso = puntos.length / maxVerticesPotrero;
  return [for (var i = 0; i < maxVerticesPotrero; i++) puntos[(i * paso).floor()]];
}
