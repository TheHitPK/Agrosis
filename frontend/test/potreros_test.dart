import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:agro_app/features/potreros/mapa.dart';
import 'package:agro_app/features/potreros/modelos.dart';
import 'package:agro_app/features/potreros/potreros_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _potrero(String id, String nombre, String estado,
        {int? diasDescanso, String? listoEl, List<Map<String, dynamic>> ocupantes = const [], int? diasOcupacion}) =>
    {
      'id': id, 'nombre': nombre,
      'vertices': [[8.0, -67.5], [8.0, -67.491], [8.009, -67.491], [8.009, -67.5]],
      'centroLat': 8.0045, 'centroLng': -67.4955, 'superficieHa': 98.3, 'pasto': 'Brachiaria',
      'descansoObjetivoDias': 28, 'activo': true, 'observacion': null, 'estado': estado,
      'diasOcupacion': diasOcupacion, 'diasDescanso': diasDescanso, 'listoEl': listoEl, 'cargaUaHa': null,
      'ocupantes': ocupantes,
    };

Map<String, dynamic> _panel({required bool movido}) => {
      'centroLat': 8.0, 'centroLng': -67.5, 'superficieTotalHa': 196.6,
      'ocupados': 1, 'listos': movido ? 0 : 1, 'enDescanso': movido ? 1 : 0,
      'potreros': [
        movido
            ? _potrero('p1', 'Potrero 1', 'DESCANSO', diasDescanso: 0, listoEl: '2027-01-02')
            : _potrero('p1', 'Potrero 1', 'OCUPADO', diasOcupacion: 12, ocupantes: [
                {'registroId': 'r1', 'rodeoId': 'ro1', 'rodeo': 'Vacas paridas', 'desde': '2026-11-23T12:00:00Z',
                  'cabezas': 40, 'ua': 36.5},
              ]),
        movido
            ? _potrero('p2', 'Potrero 2', 'OCUPADO', diasOcupacion: 0, ocupantes: [
                {'registroId': 'r2', 'rodeoId': 'ro1', 'rodeo': 'Vacas paridas', 'desde': '2026-12-05T12:00:00Z',
                  'cabezas': 40, 'ua': 36.5},
              ])
            : _potrero('p2', 'Potrero 2', 'LISTO', diasDescanso: 35),
      ],
      'rodeos': [
        {'id': 'ro1', 'nombre': 'Vacas paridas', 'cabezas': 40, 'ua': 36.5, 'potreroId': movido ? 'p2' : 'p1',
          'registroId': movido ? 'r2' : 'r1', 'desde': movido ? '2026-12-05T12:00:00Z' : '2026-11-23T12:00:00Z'},
      ],
      'fuentes': [
        {'id': 'f1', 'nombre': 'Jagüey del medio', 'tipo': 'JAGUEY', 'potreroId': 'p1', 'latitud': 8.004,
          'longitud': -67.496, 'capacidadLitros': null, 'estado': 'SECA', 'estadoDesde': '2026-11-01T12:00:00Z',
          'observacion': null},
      ],
    };

void main() {
  setUp(() => ConfigMapa.urlTeselas = null); // sin red en los tests

  test('superficie aproximada y punto dentro del polígono', () {
    const cuadrado = [LatLng(8.0, -67.5), LatLng(8.0, -67.491), LatLng(8.009, -67.491), LatLng(8.009, -67.5)];
    // PostGIS da ≈ 98 ha para este cuadrado.
    expect(hectareasAproximadas(cuadrado), closeTo(98, 1.5));
    expect(puntoEnPoligono(const LatLng(8.004, -67.495), cuadrado), isTrue);
    expect(puntoEnPoligono(const LatLng(8.02, -67.495), cuadrado), isFalse);
  });

  testWidgets('el panel muestra el estado de los potreros y mueve un rodeo', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/establecimientos/f1/pastoreo') return _json(_panel(movido: false));
        if (r.method == 'POST' && r.url.path == '/api/establecimientos/f1/pastoreo/movimientos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_panel(movido: true), 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 2000));
    await tester.pumpWidget(MaterialApp(
      home: PotrerosPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Esperanza')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('196,6'), findsOneWidget);
    expect(find.text('Ocupado'), findsOneWidget);
    expect(find.text('Listo'), findsOneWidget);
    expect(find.textContaining('12 días con Vacas paridas'), findsOneWidget);
    expect(find.text('Seca'), findsOneWidget);

    await tester.tap(find.text('Mover'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Potrero 2 · listo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Mover'));
    await tester.pumpAndSettle();

    expect(enviado!['rodeoId'], 'ro1');
    expect(enviado!['potreroId'], 'p2');
    expect(enviado!['id'], isNotEmpty);
    expect(find.text('En descanso'), findsOneWidget);
    expect(find.textContaining('En Potrero 2'), findsOneWidget);
  });

  testWidgets('un lote de cerdos se mueve a un potrero igual que un rodeo', (tester) async {
    Map<String, dynamic>? enviado;
    final panel = _panel(movido: false)
      ..['lotes'] = [
        {'id': 'l1', 'codigo': 'C-1', 'especie': 'Porcino', 'cabezas': 20, 'ua': 2.0, 'potreroId': null,
          'registroId': null, 'desde': null},
      ];
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/establecimientos/f1/pastoreo') return _json(panel);
        if (r.method == 'POST' && r.url.path == '/api/establecimientos/f1/pastoreo/movimientos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(panel, 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.operador, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 2400));
    await tester.pumpWidget(MaterialApp(
      home: PotrerosPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Esperanza')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Lotes'), findsOneWidget);
    expect(find.text('Lote C-1'), findsOneWidget);
    expect(find.textContaining('20 animales · Porcino · Sin potrero'), findsOneWidget);

    await tester.tap(find.text('Mover').last);
    await tester.pumpAndSettle();
    expect(find.text('Mover rodeo o lote'), findsOneWidget);
    await tester.tap(find.textContaining('Potrero 2 · listo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Mover'));
    await tester.pumpAndSettle();
    expect(enviado!['loteId'], 'l1');
    expect(enviado!.containsKey('rodeoId'), isFalse);
    expect(enviado!['potreroId'], 'p2');
  });

  testWidgets('avisa los potreros superpuestos y muestra el historial del agua', (tester) async {
    Map<String, dynamic>? cambio;
    final panel = _panel(movido: false);
    for (final p in panel['potreros'] as List) {
      (p as Map<String, dynamic>)['superpuestoCon'] = [p['id'] == 'p1' ? 'Potrero 2' : 'Potrero 1'];
    }
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/establecimientos/f1/pastoreo') return _json(panel);
        if (r.method == 'GET' && r.url.path == '/api/fuentes-agua/f1/historial') {
          return _json({
            'fuente': (panel['fuentes'] as List).first,
            'tramos': [
              {'estado': 'SECA', 'desde': '2026-11-01T12:00:00Z', 'hasta': null, 'dias': 36, 'observacion': 'Verano'},
              {'estado': 'OPERATIVA', 'desde': '2026-01-10T12:00:00Z', 'hasta': '2026-11-01T12:00:00Z', 'dias': 295,
                'observacion': null},
            ],
            'diasUltimoAnio': {'OPERATIVA': 295, 'SECA': 36},
          });
        }
        if (r.method == 'PUT' && r.url.path == '/api/fuentes-agua/f1/estado') {
          cambio = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(panel);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 2000));
    await tester.pumpWidget(MaterialApp(
      home: PotrerosPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Esperanza')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('El dibujo se superpone con Potrero 2'), findsOneWidget);
    expect(find.text('El dibujo se superpone con Potrero 1'), findsOneWidget);

    await tester.tap(find.text('Jagüey del medio'));
    await tester.pumpAndSettle();
    expect(find.text('En el último año: seca 36 días.'), findsOneWidget);
    expect(find.textContaining('Verano'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Operativa'));
    await tester.pumpAndSettle();
    expect(find.text('Desde cuándo'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(cambio!['estado'], 'OPERATIVA');
    expect(cambio!['fecha'], isNotNull);
    expect(find.text('En el último año: seca 36 días.'), findsNothing); // se cerró la hoja
  });
}
