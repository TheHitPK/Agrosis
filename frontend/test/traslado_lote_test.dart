import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/lotes/modelos.dart';
import 'package:agro_app/features/lotes/traslado_lote_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _guia(String id, String numero, String motivo) => {
      'id': id, 'establecimientoId': 'f1', 'numero': numero, 'motivo': motivo, 'emitida': '2026-12-01',
      'vence': '2026-12-08', 'destino': 'Hato El Destino', 'estado': 'VIGENTE', 'cabezas': 480, 'vendidos': 0,
      'documentoId': null,
    };

final _lote = Lote.desdeJson(const {
  'id': 'l1', 'establecimientoId': 'f1', 'codigo': 'G1-L1', 'especieId': 6, 'especie': 'Porcino',
  'proposito': 'ENGORDE', 'ubicacion': 'Galpón 1', 'estado': 'ACTIVO', 'fechaIngreso': '2026-11-01T12:00:00Z',
  'edadDias': 60, 'cantidadInicial': 500, 'cantidadActual': 480, 'muertes': 20,
});

void main() {
  testWidgets('traslada el lote entero con su nueva ubicación y la guía de traslado', (tester) async {
    Map<String, dynamic>? enviado;
    String? filtroGuias;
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
          filtroGuias = r.url.query;
          return _json([_guia('g1', 'SIG-T', 'TRASLADO'), _guia('g2', 'SIG-V', 'VENTA')]);
        }
        if (r.method == 'POST' && ruta == '/api/lotes/l1/eventos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({}, 200);
        }
        return http.Response('no', 404);
      }),
    );
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    bool? resultado;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => resultado = await Navigator.of(context)
                .push<bool>(MaterialPageRoute(builder: (_) => TrasladoLotePage(api: api, lote: _lote))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(filtroGuias, 'loteId=l1');
    expect(find.textContaining('480'), findsOneWidget);

    // Sin destino no se envía.
    await tester.tap(find.text('Trasladar el lote'));
    await tester.pumpAndSettle();
    expect(find.text('Elige la finca de destino'), findsOneWidget);
    expect(enviado, isNull);

    await tester.tap(find.text('Finca de destino'));
    await tester.pumpAndSettle();
    expect(find.text('La Guía'), findsNothing); // la finca de origen no se ofrece
    await tester.tap(find.text('El Destino').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Ubicación en la finca de destino (opcional)'), ' Galpón 3 ');

    await tester.tap(find.text('Sin guía'));
    await tester.pumpAndSettle();
    expect(find.text('SIG-V · vence 08/12/2026'), findsNothing); // solo las de traslado
    await tester.tap(find.text('SIG-T · vence 08/12/2026').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trasladar el lote'));
    await tester.pumpAndSettle();
    expect(enviado!['tipo'], 'TRASLADO');
    expect(enviado!['id'], isNotEmpty);
    expect(enviado!['cantidad'], isNull); // va el lote entero
    expect(enviado!['datos'], {'destinoId': 'f2', 'ubicacion': 'Galpón 3', 'guiaId': 'g1'});
    expect(resultado, isTrue);
  });

  test('el historial describe el traslado', () {
    final e = EventoLote.desdeJson(const {
      'id': 'e1', 'fecha': '2026-12-05T12:00:00Z', 'tipo': 'TRASLADO', 'cantidad': 480,
      'datos': {'fincaOrigen': 'La Guía', 'fincaDestino': 'El Destino', 'ubicacion': 'Galpón 3',
        'guiaMovilizacion': 'SIG-T'},
    });
    expect(e.resumen(6), 'De La Guía a El Destino · Galpón 3 · guía SIG-T');
  });
}
