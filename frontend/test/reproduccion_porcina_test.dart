import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/produccion/modelos.dart';
import 'package:agro_app/features/produccion/nuevo_evento_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _cerda() => {
      'animal': {
        'id': 'c1', 'establecimientoId': 'f1', 'identificacion': 'C-7', 'nombre': null, 'sexo': 'H',
        'especieId': 2, 'raza': null, 'categoriaEtiqueta': 'Cerda', 'edadMeses': 20, 'rodeo': null,
        'estado': 'ACTIVO', 'pesoActualKg': null, 'fechaUltimoPeso': null, 'estadoReproductivo': 'VACIA',
        'retiroCarneHasta': null, 'condicionCorporal': null, 'fotoId': null,
      },
      'qrUrl': null, 'fechaNacimiento': null, 'origen': 'COMPRA', 'madre': null, 'padre': null, 'crias': [],
      'numeroPartos': 3, 'fechaUltimoParto': null, 'destetado': true, 'fechaBaja': null, 'gdpKgDia': null,
      'amamantando': null, 'comoPadre': null, 'eventos': [],
      'salud': {
        'retiroCarneHasta': null, 'retiroLecheHasta': null, 'condicionCorporal': null, 'apetito': null,
        'fechaUltimaRevision': null, 'proximasDosis': [],
      },
      'reproduccion': {
        'celosServidos': 0, 'camadaAlPie': 11, 'fechaPartoCamada': '2026-11-15', 'diasLactancia': 25,
        'partosRegistrados': 2, 'intervaloPartosDias': 150, 'promedioNacidosVivos': 11.5,
        'promedioNacidosTotales': 12.5, 'promedioDestetados': 10.0, 'mortalidadLactanciaPct': 8.7,
        'destetadosPorAnio': 24.3,
      },
    };

/// Lo último que la app envió como evento de la cerda.
Map<String, dynamic>? _enviado;

Future<void> _abrir(WidgetTester tester, TipoEvento tipo, {List<Object> lotes = const []}) async {
  _enviado = null;
  final api = ApiClient(
    baseUrl: 'http://api',
    cliente: MockClient((r) async {
      if (r.url.path == '/api/establecimientos/f1/lotes') return _json(lotes);
      if (r.url.path == '/api/establecimientos/f1/animales') return _json([]);
      if (r.method == 'POST' && r.url.path == '/api/animales/c1/eventos') {
        _enviado = jsonDecode(r.body) as Map<String, dynamic>;
        return _json(_cerda());
      }
      return http.Response('no', 404);
    }),
  );
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => mostrarNuevoEvento(context,
              api: api, detalle: AnimalDetalle.desdeJson(_cerda()), establecimientoId: 'f1', tipoInicial: tipo),
          child: const Text('abrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  test('la ficha de la cerda trae los índices de la granja', () {
    final r = AnimalDetalle.desdeJson(_cerda()).reproduccion!;
    expect(r.camadaAlPie, 11);
    expect(r.destetadosPorAnio, 24.3);
    expect(r.conIndicadores, isTrue);
  });

  testWidgets('el parto de la cerda cuenta la camada, sin cría individual', (tester) async {
    await _abrir(tester, TipoEvento.parto);

    expect(find.text('Registrar la cría'), findsNothing);
    expect(find.text('Destete de la camada'), findsOneWidget);
    await tester.tap(find.text('Guardar parto'));
    await tester.pumpAndSettle();
    expect(find.text('Requerido'), findsOneWidget); // los vivos son obligatorios

    await tester.enterText(find.widgetWithText(TextFormField, 'Nacidos vivos'), '12');
    await tester.enterText(find.widgetWithText(TextFormField, 'Momificados'), '1');
    await tester.tap(find.text('Guardar parto'));
    await tester.pumpAndSettle();
    expect(_enviado!['datos'], {'nacidosVivos': 12, 'momificados': 1});
    expect(_enviado!.containsKey('cria'), isFalse);
  });

  testWidgets('el destete suma la camada a un lote abierto o la vende', (tester) async {
    await _abrir(tester, TipoEvento.desteteCamada, lotes: [
      {'id': 'l1', 'codigo': 'ENG-1', 'especieId': 2, 'cantidadActual': 30, 'ubicacion': 'Corral 2'},
      {'id': 'l2', 'codigo': 'POLLOS', 'especieId': 6, 'cantidadActual': 900, 'ubicacion': null},
    ]);
    expect(find.text('Camada al pie: 11 lechones · 25 días de nacidos'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Lechones destetados'), '10');

    await tester.tap(find.text('A un lote'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('POLLOS · 900 cerdos'), findsNothing); // solo lotes de cerdos
    await tester.tap(find.text('ENG-1 · 30 cerdos · Corral 2').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Se venden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar destete de la camada'));
    await tester.pumpAndSettle();
    expect(find.text('Indica el precio'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Precio total'), '350');
    await tester.tap(find.text('Guardar destete de la camada'));
    await tester.pumpAndSettle();
    expect(_enviado!['tipo'], 'DESTETE_CAMADA');
    expect(_enviado!['datos'], {'destetados': 10, 'precioUsd': 350});
  });
}
