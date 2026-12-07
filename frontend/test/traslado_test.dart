import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/produccion/modelos.dart';
import 'package:agro_app/features/produccion/traslado_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _guia(String id, String numero, String motivo) => {
      'id': id, 'establecimientoId': 'f1', 'numero': numero, 'motivo': motivo, 'emitida': '2026-12-01',
      'vence': '2026-12-08', 'destino': 'Hato El Destino', 'estado': 'VIGENTE', 'cabezas': 2, 'vendidos': 0,
      'documentoId': null,
    };

void main() {
  testWidgets('traslada los animales elegidos a otra finca con su rodeo y la guía', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (ruta == '/api/establecimientos') {
          return _json([
            {'id': 'f1', 'nombre': 'La Guía'},
            {'id': 'f2', 'nombre': 'El Destino'},
          ]);
        }
        if (ruta == '/api/establecimientos/f1/guias') {
          return _json([_guia('g1', 'SIG-T', 'TRASLADO'), _guia('g2', 'SIG-V', 'VENTA')]);
        }
        if (ruta == '/api/establecimientos/f2/rodeos') {
          return _json([
            {'id': 'r1', 'nombre': 'Ceba', 'proposito': 'CEBA'},
          ]);
        }
        if (r.method == 'POST' && ruta == '/api/establecimientos/f1/traslados') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({'trasladoId': enviado!['id'], 'registrados': 1, 'yaRegistrados': 0, 'animales': []}, 201);
        }
        return http.Response('no', 404);
      }),
    );
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    bool? resultado;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => resultado = await Navigator.of(context).push<bool>(MaterialPageRoute(
              builder: (_) => TrasladoPage(
                api: api,
                establecimientoId: 'f1',
                animales: const [AnimalRef('a1', 'V-1', null), AnimalRef('a2', 'V-2', null)],
              ),
            )),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // Sin destino no se envía.
    await tester.tap(find.text('Trasladar 2 animales'));
    await tester.pumpAndSettle();
    expect(find.text('Elige la finca de destino'), findsOneWidget);
    expect(enviado, isNull);
    expect(find.text('La Guía'), findsNothing); // la finca de origen no se ofrece

    await tester.tap(find.text('Finca de destino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('El Destino').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin rodeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ceba').last);
    await tester.pumpAndSettle();

    // Solo se ofrecen las guías de traslado.
    await tester.tap(find.text('Sin guía'));
    await tester.pumpAndSettle();
    expect(find.text('SIG-V · vence 08/12/2026'), findsNothing);
    await tester.tap(find.text('SIG-T · vence 08/12/2026').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('V-2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trasladar 1 animal'));
    await tester.pumpAndSettle();

    expect(enviado!['destinoId'], 'f2');
    expect(enviado!['rodeoId'], 'r1');
    expect(enviado!['guiaId'], 'g1');
    expect(enviado!['animalIds'], ['a1']);
    expect(resultado, isTrue);
  });
}
