import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:agro_app/features/finanzas/notas_entrega.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _venta(String id, String arete, num? precio, {String? nota}) => {
      'eventoId': id, 'fecha': '2026-12-05T14:00:00Z', 'animalId': 'a-$id', 'identificacion': arete,
      'nombreAnimal': null, 'establecimientoId': 'f1', 'pesoKg': 480, 'precioUsd': precio,
      'comprador': 'Don Pepe', 'guiaMovilizacion': null, 'tipo': 'ANIMAL', 'loteId': null, 'cantidad': 1,
      'notaId': nota == null ? null : 'n0', 'notaNumero': nota,
    };

final _nota = {
  'id': 'n1', 'numero': 'NE-000001', 'fecha': '2026-12-07', 'estado': 'EMITIDA', 'motivoAnulacion': null,
  'establecimientoId': 'f1', 'finca': 'La Ceiba', 'fincaUbicacion': 'Calabozo, Guárico', 'emisor': 'Hato Notas',
  'emisorRif': 'J-12345678-9', 'contactoId': 'c1', 'receptor': 'Carnicería Don Pepe', 'receptorRif': 'V-12345678-9',
  'receptorTelefono': null, 'receptorDireccion': 'Calabozo', 'tasaBcv': 50, 'totalUsd': 1100, 'totalBs': 55000,
  'observacion': null, 'creadoEn': '2026-12-07T15:00:00Z',
  'lineas': [
    {'linea': 1, 'eventoId': 'v1', 'origen': 'ANIMAL', 'descripcion': 'Animal T-1 · 480 kg', 'cantidad': 1,
      'pesoKg': 480, 'montoUsd': 1100, 'montoBs': 55000},
  ],
};

void main() {
  testWidgets('la nota se arma con las ventas sin nota y con precio', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path == '/api/contactos') {
          return _json([
            {'id': 'c1', 'tipo': 'CLIENTE', 'nombre': 'Carnicería Don Pepe', 'rif': 'V-12345678-9'},
          ]);
        }
        if (r.url.path == '/api/finanzas/tasa-reciente') return _json({'tasaBcv': 50});
        if (r.url.path == '/api/finanzas/ventas') {
          return _json([
            _venta('v1', 'T-1', 1100),
            _venta('v2', 'T-2', null),
            _venta('v3', 'T-3', 900, nota: 'NE-000009'),
          ]);
        }
        if (r.method == 'POST' && r.url.path == '/api/finanzas/notas') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_nota, 201);
        }
        return http.Response('no', 404);
      }),
    );

    NotaEntrega? emitida;
    await tester.binding.setSurfaceSize(const Size(500, 1600));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => emitida = await Navigator.of(context).push<NotaEntrega>(MaterialPageRoute(
            builder: (_) => NuevaNotaPage(
              api: api,
              fincas: const [Establecimiento(id: 'f1', nombre: 'La Ceiba')],
            ),
          )),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // Solo T-1: T-2 no tiene precio y T-3 ya está en otra nota.
    expect(find.text('T-1'), findsOneWidget);
    expect(find.text('T-2'), findsNothing);
    expect(find.text('T-3'), findsNothing);
    expect(find.textContaining('1 venta sin precio no aparece'), findsOneWidget);
    expect(find.text('50'), findsOneWidget); // tasa propuesta

    await tester.tap(find.widgetWithText(FilledButton, 'Emitir nota'));
    await tester.pumpAndSettle();
    expect(find.text('Elige a quién se le entrega'), findsOneWidget);

    await tester.tap(find.text('Entregado a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carnicería Don Pepe · V-12345678-9').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('T-1'));
    await tester.pumpAndSettle();
    expect(find.text('1 venta · USD 1.100,00'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Emitir nota'));
    await tester.pumpAndSettle();

    expect(enviado!['contactoId'], 'c1');
    expect(enviado!['eventoIds'], ['v1']);
    expect(enviado!['tasaBcv'], 50);
    expect(enviado!['establecimientoId'], 'f1');
    expect(emitida!.numero, 'NE-000001');
  });

  testWidgets('la ficha muestra la nota y el PDF se genera', (tester) async {
    final nota = NotaEntrega.desdeJson(_nota);
    final api = ApiClient(baseUrl: 'http://api', cliente: MockClient((_) async => http.Response('no', 404)));
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(home: NotaEntregaPage(api: api, nota: nota)));
    await tester.pumpAndSettle();
    expect(find.text('Nota NE-000001'), findsOneWidget);
    expect(find.text('Carnicería Don Pepe'), findsOneWidget);
    expect(find.text('USD 1.100,00'), findsWidgets);
    expect(find.text('Bs 55.000,00 · tasa 50'), findsOneWidget);
    expect(find.text(leyendaNoFiscal), findsOneWidget);

    final pdf = await tester.runAsync(() => generarPdfNota(nota));
    expect(String.fromCharCodes(pdf!.take(5)), '%PDF-');
  });
}
