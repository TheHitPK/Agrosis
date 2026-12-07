import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/produccion/modelos.dart';
import 'package:agro_app/features/produccion/nuevo_evento_sheet.dart';
import 'package:agro_app/features/sanidad/guias.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _animal() => {
      'id': 'a1', 'establecimientoId': 'f1', 'identificacion': 'V-1', 'nombre': null, 'sexo': 'M',
      'especieId': 1, 'raza': null, 'categoriaEtiqueta': 'Toro', 'edadMeses': 30, 'rodeo': null,
      'estado': 'ACTIVO', 'pesoActualKg': 450, 'fechaUltimoPeso': null, 'estadoReproductivo': null,
      'retiroCarneHasta': null, 'condicionCorporal': null, 'fotoId': null,
    };

Map<String, dynamic> _detalle() => {
      'animal': _animal(), 'qrUrl': null, 'fechaNacimiento': '2024-06-01', 'origen': 'COMPRA', 'madre': null,
      'padre': null, 'crias': [], 'numeroPartos': 0, 'fechaUltimoParto': null, 'destetado': true,
      'fechaBaja': null, 'gdpKgDia': null, 'amamantando': null, 'comoPadre': null, 'eventos': [],
      'salud': {
        'retiroCarneHasta': null, 'retiroLecheHasta': null, 'condicionCorporal': null, 'apetito': null,
        'fechaUltimaRevision': null, 'proximasDosis': [],
      },
    };

Map<String, dynamic> _guia(String id, String numero, String estado) => {
      'id': id, 'establecimientoId': 'f1', 'numero': numero, 'motivo': 'VENTA', 'emitida': '2026-12-05',
      'vence': '2026-12-08', 'destino': 'Frigorífico Los Llanos', 'estado': estado, 'cabezas': 2, 'vendidos': 0,
      'documentoId': null,
    };

void _pantallaAlta(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('la venta se enlaza con una guía vigente del animal', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path == '/api/establecimientos/f1/guias') {
          expect(r.url.queryParameters['animalId'], 'a1');
          return _json([_guia('g1', 'SIG-001', 'VIGENTE'), _guia('g2', 'SIG-OLD', 'VENCIDA')]);
        }
        if (r.method == 'POST' && r.url.path == '/api/animales/a1/eventos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_detalle());
        }
        return http.Response('no', 404);
      }),
    );
    _pantallaAlta(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => mostrarNuevoEvento(context,
                api: api,
                detalle: AnimalDetalle.desdeJson(_detalle()),
                establecimientoId: 'f1',
                tipoInicial: TipoEvento.venta),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Elegir o registrar la guía SIGMAV'));
    await tester.pumpAndSettle();
    expect(find.text('SIG-OLD'), findsNothing); // la vencida no se ofrece
    await tester.tap(find.text('SIG-001'));
    await tester.pumpAndSettle();
    expect(find.text('SIG-001 · vence 08/12/2026'), findsOneWidget);
    expect(find.text('O solo el N° de guía (opcional)'), findsNothing);

    await tester.tap(find.text('Guardar venta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    final datos = enviado!['datos'] as Map<String, dynamic>;
    expect(datos['guiaId'], 'g1');
    expect(datos.containsKey('guiaMovilizacion'), isFalse);
  });

  testWidgets('registra la guía con el animal ya marcado y sus certificados', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (ruta == '/api/establecimientos/f1/animales') return _json([_animal()]);
        if (ruta == '/api/establecimientos/f1/lotes') return _json([]);
        if (r.method == 'POST' && ruta == '/api/establecimientos/f1/guias') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({..._guia(enviado!['id'] as String, 'SIG-777', 'VIGENTE'), 'animales': [], 'lotes': []}, 201);
        }
        return http.Response('no', 404);
      }),
    );
    _pantallaAlta(tester);
    Guia? creada;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => creada = await mostrarNuevaGuia(context,
                api: api, establecimientoId: 'f1', animal: const AnimalRef('a1', 'V-1', null)),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('1 animal · cambiar'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'N° de guía'), 'sig-777');
    await tester.enterText(find.widgetWithText(TextFormField, 'Destino'), 'Frigorífico Los Llanos');
    await tester.enterText(find.widgetWithText(TextFormField, 'RIF del destino (opcional)'), 'J123');
    await tester.tap(find.text('Brucelosis'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'N° de certificado de Brucelosis (opcional)'), 'B-77');

    // RIF mal escrito: error en línea, no se envía.
    await tester.tap(find.text('Guardar guía'));
    await tester.pumpAndSettle();
    expect(find.text('RIF no válido'), findsOneWidget);
    expect(enviado, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'RIF del destino (opcional)'), 'J-12345678-9');
    await tester.tap(find.text('Guardar guía'));
    await tester.pumpAndSettle();

    expect(enviado!['numero'], 'SIG-777');
    expect(enviado!['motivo'], 'VENTA');
    expect(enviado!['animalIds'], ['a1']);
    expect(enviado!.containsKey('lotes'), isFalse);
    expect(enviado!['certificados'], [
      {'tipo': 'BRUCELOSIS', 'numero': 'B-77'},
    ]);
    expect(creada!.numero, 'SIG-777');
  });
}
