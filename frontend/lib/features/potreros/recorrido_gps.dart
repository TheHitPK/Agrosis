/// Caminar (o recorrer a caballo, en moto) la cerca con el GPS del teléfono:
/// se juntan las posiciones buenas y al terminar se arma el borde del potrero.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'importar.dart' show maxVerticesPotrero, reducirVertices;

/// Una lectura del GPS.
class PuntoGps {
  const PuntoGps(this.punto, this.precisionM);

  final LatLng punto;

  /// Radio de error que informa el teléfono, en metros.
  final double precisionM;
}

/// Error para mostrar (GPS apagado, permiso negado…).
class ErrorGps implements Exception {
  const ErrorGps(this.mensaje);

  final String mensaje;

  @override
  String toString() => mensaje;
}

/// De dónde salen las posiciones; los tests pasan una propia.
typedef FuenteGps = Stream<PuntoGps> Function();

const _distancia = Distance();

/// El recorrido en curso. Descarta lecturas imprecisas y las que casi no se
/// movieron (el teléfono quieto en la mano da saltos de pocos metros).
class Recorrido {
  /// Lecturas con más error que esto no se usan.
  static const precisionMaximaM = 20.0;

  /// Distancia mínima desde el último punto guardado.
  static const pasoMinimoM = 4.0;

  /// A esta distancia del inicio (después de andar un trecho) se puede cerrar.
  static const cierreM = 20.0;

  final List<LatLng> puntos = [];
  double distanciaM = 0;
  double? ultimaPrecisionM;
  int descartados = 0;

  /// Agrega la lectura si sirve. Devuelve true si quedó en el recorrido.
  bool agregar(PuntoGps l) {
    ultimaPrecisionM = l.precisionM;
    if (l.precisionM > precisionMaximaM) {
      descartados++;
      return false;
    }
    if (puntos.isNotEmpty) {
      final d = _distancia(puntos.last, l.punto);
      if (d < math.max(pasoMinimoM, l.precisionM / 2)) return false;
      distanciaM += d;
    }
    puntos.add(l.punto);
    return true;
  }

  /// Quita el último tramo (hasta [metros] hacia atrás), por si se marcó un desvío.
  void deshacer({double metros = 20}) {
    var quitado = 0.0;
    while (puntos.length > 1 && quitado < metros) {
      final d = _distancia(puntos[puntos.length - 2], puntos.last);
      quitado += d;
      distanciaM -= d;
      puntos.removeLast();
    }
    if (puntos.length == 1 && quitado < metros) {
      puntos.clear();
      distanciaM = 0;
    }
  }

  /// Distancia en metros del último punto al primero (null sin puntos).
  double? get alInicioM => puntos.length < 2 ? null : _distancia(puntos.last, puntos.first);

  /// Ya se dio la vuelta: se anduvo un trecho y se volvió cerca del inicio.
  bool get cerrado => distanciaM >= 4 * cierreM && (alInicioM ?? double.infinity) <= cierreM;

  /// El borde para el potrero: sin el tramo final que se encima con el inicio,
  /// simplificado (los puntos casi alineados sobran) y con a lo sumo 500 vértices.
  List<LatLng> borde({double toleranciaM = 2}) {
    if (puntos.length < 3) return [...puntos];
    final p = [...puntos];
    // Al cerrar se suele pasar un poco del inicio: esos puntos cruzarían el borde.
    while (p.length > 3 && _distancia(p.last, p.first) < cierreM / 2) {
      p.removeLast();
    }
    final simple = simplificarRecorrido(p, toleranciaM);
    return simple.length > maxVerticesPotrero ? reducirVertices(simple) : simple;
  }
}

/// Douglas-Peucker sobre una proyección local en metros (sirve para una finca).
List<LatLng> simplificarRecorrido(List<LatLng> puntos, double toleranciaM) {
  if (puntos.length < 3) return [...puntos];
  final lat0 = puntos.first.latitude * math.pi / 180;
  final xy = [
    for (final p in puntos)
      (
        (p.longitude - puntos.first.longitude) * 111320 * math.cos(lat0),
        (p.latitude - puntos.first.latitude) * 110540,
      ),
  ];
  final guardar = List<bool>.filled(puntos.length, false)
    ..[0] = true
    ..[puntos.length - 1] = true;
  final pila = <(int, int)>[(0, puntos.length - 1)];
  while (pila.isNotEmpty) {
    final (a, b) = pila.removeLast();
    var lejos = -1.0;
    var indice = -1;
    for (var i = a + 1; i < b; i++) {
      final d = _distanciaASegmento(xy[i], xy[a], xy[b]);
      if (d > lejos) {
        lejos = d;
        indice = i;
      }
    }
    if (indice >= 0 && lejos > toleranciaM) {
      guardar[indice] = true;
      pila
        ..add((a, indice))
        ..add((indice, b));
    }
  }
  return [
    for (var i = 0; i < puntos.length; i++)
      if (guardar[i]) puntos[i],
  ];
}

double _distanciaASegmento((double, double) p, (double, double) a, (double, double) b) {
  final dx = b.$1 - a.$1;
  final dy = b.$2 - a.$2;
  final largo2 = dx * dx + dy * dy;
  var t = largo2 == 0 ? 0.0 : ((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / largo2;
  t = t.clamp(0.0, 1.0);
  final x = a.$1 + t * dx - p.$1;
  final y = a.$2 + t * dy - p.$2;
  return math.sqrt(x * x + y * y);
}

/// Posiciones del GPS del teléfono. Pide el permiso si hace falta; lanza
/// [ErrorGps] si el GPS está apagado o el permiso fue negado.
Stream<PuntoGps> gpsDelTelefono() async* {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const ErrorGps('El GPS del teléfono está apagado. Enciende la ubicación y vuelve a intentar.');
  }
  var permiso = await Geolocator.checkPermission();
  if (permiso == LocationPermission.denied) permiso = await Geolocator.requestPermission();
  if (permiso == LocationPermission.denied) {
    throw const ErrorGps('Sin permiso de ubicación no se puede caminar la cerca.');
  }
  if (permiso == LocationPermission.deniedForever) {
    throw const ErrorGps('El permiso de ubicación está negado. Actívalo en los ajustes del teléfono.');
  }
  final LocationSettings ajustes = switch (defaultTargetPlatform) {
    _ when kIsWeb => const LocationSettings(accuracy: LocationAccuracy.best),
    TargetPlatform.android => AndroidSettings(
        accuracy: LocationAccuracy.best,
        intervalDuration: const Duration(seconds: 1),
        // Sigue midiendo con la pantalla apagada (servicio con notificación).
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Marcando la cerca',
          notificationText: 'Agrosis está guardando el recorrido con el GPS',
          notificationChannelName: 'Recorrido de la cerca',
          enableWakeLock: true,
        ),
      ),
    TargetPlatform.iOS => AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        allowBackgroundLocationUpdates: false,
      ),
    _ => const LocationSettings(accuracy: LocationAccuracy.best),
  };
  yield* Geolocator.getPositionStream(locationSettings: ajustes)
      .map((p) => PuntoGps(LatLng(p.latitude, p.longitude), p.accuracy));
}
