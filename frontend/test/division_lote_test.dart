import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/lotes/division_lote_page.dart';
import 'package:agro_app/features/lotes/modelos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

final _lote = Lote.desdeJson({
  'id': 'l1', 'establecimientoId': 'f1', 'codigo': 'G1-L14', 'especieId': 6, 'especie': 'Pollo de engorde',
  'raza': null, 'proposito': 'ENGORDE', 'ubicacion': 'Galpón 1', 'estado': 'ACTIVO',
  'fechaIngreso': '2026-11-01T12:00:00Z', 'fechaCierre': null, 'edadDias': 34, 'cantidadInicial': 1000,
  'cantidadActual': 980, 'muertes': 20, 'mortalidadPct': 2, 'pesoPromedioKg': 2.2,
  'fechaUltimoPeso': '2026-12-03T12:00:00Z', 'retiroCarneHasta': null,
});

void main() {
  test('el historial describe la división y el ingreso del lote nuevo', () {
    final salida = EventoLote.desdeJson({
      'id': 'e1', 'fecha': '2026-12-05T12:00:00Z', 'tipo': 'DIVISION', 'cantidad': 300, 'kg': null,
      'datos': {'codigoNuevo': 'G1-L15', 'fincaDestino': 'El Destino', 'guiaMovilizacion': 'SIG-9'},
      'observacion': null, 'anulado': false,
    });
    expect(salida.tipo.esSalida, isTrue);
    expect(salida.resumen(6), contains('al lote G1-L15 · en El Destino · guía SIG-9'));
    final ingreso = EventoLote.desdeJson({
      'id': 'e2', 'fecha': '2026-12-05T12:00:00Z', 'tipo': 'INGRESO', 'cantidad': 300, 'kg': 2.2,
      'datos': {'origenCodigo': 'G1-L14'}, 'observacion': null, 'anulado': false,
    });
    expect(ingreso.resumen(6), contains('separados del lote G1-L14'));
  });

  testWidgets('separa parte del lote a otra finca con su guía', (tester) async {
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
          return _json([
            {'id': 'g1', 'establecimientoId': 'f1', 'numero': 'SIG-9', 'motivo': 'TRASLADO',
              'emitida': '2026-12-01', 'vence': '2099-12-31', 'destino': 'El Destino', 'estado': 'VIGENTE',
              'cabezas': 300},
          ]);
        }
        if (r.method == 'POST' && ruta == '/api/lotes/l1/division') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({}, 201);
        }
        return http.Response('no', 404);
      }),
    );

    String? aviso;
    await tester.binding.setSurfaceSize(const Size(600, 1400));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => aviso = await Navigator.of(context).push<String>(
                MaterialPageRoute(builder: (_) => DivisionLotePage(api: api, lote: _lote))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // No se puede dejar el lote vacío.
    await tester.enterText(find.widgetWithText(TextFormField, 'Cuántos pasan'), '980');
    await tester.tap(find.text('Partir el lote'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tienen que quedar animales'), findsOneWidget);
    expect(enviado, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Cuántos pasan'), '300');
    await tester.enterText(find.widgetWithText(TextFormField, 'Código del lote nuevo'), 'g1-l15');
    await tester.tap(find.text('Esta misma finca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('El Destino').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin guía'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('SIG-9').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Partir el lote'));
    await tester.pumpAndSettle();

    expect(enviado!['cantidad'], 300);
    expect(enviado!['codigo'], 'G1-L15');
    expect(enviado!['destinoId'], 'f2');
    expect(enviado!['guiaId'], 'g1');
    expect(enviado!['id'], isNotEmpty);
    expect(aviso, '300 aves al lote G1-L15 en El Destino');
  });
}
