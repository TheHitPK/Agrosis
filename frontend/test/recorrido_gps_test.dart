import 'dart:async';
import 'dart:math' as math;

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/potreros/editor_potrero_page.dart';
import 'package:agro_app/features/potreros/mapa.dart';
import 'package:agro_app/features/potreros/modelos.dart';
import 'package:agro_app/features/potreros/recorrido_gps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _inicio = LatLng(8.0, -67.5);

/// Punto a [este] y [norte] metros del inicio.
LatLng _a(double este, double norte) => LatLng(
      _inicio.latitude + norte / 110540,
      _inicio.longitude + este / (111320 * math.cos(_inicio.latitude * math.pi / 180)),
    );

/// La vuelta a un cuadrado de 200 m (4 ha) cada 5 m, con un poco de temblor del
/// GPS, lecturas malas de vez en cuando y pasándose un poco del inicio al cerrar.
List<PuntoGps> _vueltaAlCuadrado() {
  final azar = math.Random(7);
  double temblor() => (azar.nextDouble() - 0.5) * 1.2;
  final lecturas = <PuntoGps>[];
  void tramo(double x0, double y0, double x1, double y1) {
    for (var i = 0; i < 40; i++) {
      final f = i / 40;
      lecturas.add(PuntoGps(_a(x0 + (x1 - x0) * f + temblor(), y0 + (y1 - y0) * f + temblor()), 5));
      if (i % 9 == 4) lecturas.add(PuntoGps(_a(x0 + 60, y0 - 80), 45)); // salto con señal mala
      if (i % 13 == 6) lecturas.add(PuntoGps(lecturas.last.punto, 5)); // quieto
    }
  }

  tramo(0, 0, 200, 0);
  tramo(200, 0, 200, 200);
  tramo(200, 200, 0, 200);
  tramo(0, 200, 0, 0);
  for (var i = 0; i < 4; i++) {
    lecturas.add(PuntoGps(_a(i * 5.0, 0), 5)); // se pasa del inicio
  }
  return lecturas;
}

void main() {
  setUp(() => ConfigMapa.urlTeselas = null);

  test('la vuelta a la cerca da un borde de pocas esquinas con la superficie correcta', () {
    final r = Recorrido();
    for (final l in _vueltaAlCuadrado()) {
      r.agregar(l);
    }
    expect(r.descartados, greaterThan(0));
    expect(r.distanciaM, closeTo(800, 40));
    expect(r.cerrado, isTrue);

    final borde = r.borde();
    expect(borde.length, inInclusiveRange(4, 12));
    expect(hectareasAproximadas(borde), closeTo(4, 0.2));
    // El tramo final que se encima con el inicio no queda en el borde.
    expect(const Distance()(borde.last, borde.first), greaterThan(Recorrido.cierreM / 2));
  });

  test('deshacer quita el último tramo', () {
    final r = Recorrido();
    for (var i = 0; i <= 20; i++) {
      r.agregar(PuntoGps(_a(i * 5.0, 0), 4));
    }
    expect(r.distanciaM, closeTo(100, 1));
    r.deshacer();
    expect(r.distanciaM, closeTo(80, 1));
    expect(r.cerrado, isFalse);
  });

  testWidgets('el editor marca el potrero caminando la cerca', (tester) async {
    final gps = StreamController<PuntoGps>();
    final panel = PanelPastoreo.desdeJson({
      'centroLat': 8.0, 'centroLng': -67.5, 'superficieTotalHa': 0,
      'ocupados': 0, 'listos': 0, 'enDescanso': 0,
      'potreros': <Object>[], 'rodeos': <Object>[], 'lotes': <Object>[], 'fuentes': <Object>[],
    });
    final api = ApiClient(baseUrl: 'http://api', cliente: MockClient((_) async => http.Response('no', 404)));

    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EditorPotreroPage(api: api, establecimientoId: 'f1', panel: panel, fuenteGps: () => gps.stream),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Caminar la cerca con el GPS'));
    await tester.pumpAndSettle();
    expect(find.text('Buscando la señal del GPS…'), findsOneWidget);

    for (final l in _vueltaAlCuadrado()) {
      gps.add(l);
      await tester.pump();
    }
    expect(find.text('Volviste al inicio: ya puedes terminar'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Terminar'));
    await tester.pumpAndSettle();

    expect(find.textContaining('esquinas · ≈ 4'), findsOneWidget);
    unawaited(gps.close()); // la pantalla ya canceló la suscripción
  });

  testWidgets('sin permiso del GPS se ve el motivo', (tester) async {
    final panel = PanelPastoreo.desdeJson({
      'centroLat': 8.0, 'centroLng': -67.5, 'superficieTotalHa': 0,
      'ocupados': 0, 'listos': 0, 'enDescanso': 0,
      'potreros': <Object>[], 'rodeos': <Object>[], 'fuentes': <Object>[],
    });
    final api = ApiClient(baseUrl: 'http://api', cliente: MockClient((_) async => http.Response('no', 404)));
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EditorPotreroPage(
        api: api,
        establecimientoId: 'f1',
        panel: panel,
        fuenteGps: () => Stream.error(const ErrorGps('Sin permiso de ubicación no se puede caminar la cerca.')),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Caminar la cerca con el GPS'));
    await tester.pumpAndSettle();
    expect(find.text('Sin permiso de ubicación no se puede caminar la cerca.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });
}
