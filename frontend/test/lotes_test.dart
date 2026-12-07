import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/lotes/lote_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _detalle({required int actual, required int muertes, List<Map<String, dynamic>> extra = const []}) => {
      'lote': {
        'id': 'l1', 'establecimientoId': 'f1', 'codigo': 'G1-L14', 'especieId': 6, 'especie': 'Pollo de engorde',
        'raza': null, 'proposito': 'ENGORDE', 'ubicacion': 'Galpón 1', 'estado': 'ACTIVO',
        'fechaIngreso': '2026-11-01T12:00:00Z', 'fechaCierre': null, 'edadDias': 34, 'cantidadInicial': 1000,
        'cantidadActual': actual, 'muertes': muertes, 'mortalidadPct': muertes / 10, 'pesoPromedioKg': 2.2,
        'fechaUltimoPeso': '2026-12-03T12:00:00Z', 'retiroCarneHasta': null,
      },
      'edadIngresoDias': 1,
      'indicadores': {
        'mortalidadPct': muertes / 10, 'conversion': 1.66, 'gananciaDiariaG': 63.4, 'posturaPct': null,
        'huevosTotal': 0, 'huevos7Dias': null, 'alimentoKg': 3500, 'consumoGDia': 145.0, 'descartes': 0,
        'vendidos': 0, 'kgVendidos': 0,
      },
      'eventos': [
        ...extra,
        {
          'id': 'e0', 'fecha': '2026-11-01T12:00:00Z', 'tipo': 'INGRESO', 'cantidad': 1000, 'kg': 0.045,
          'datos': {}, 'observacion': null, 'anulado': false, 'registradoEn': '2026-11-01T12:00:00Z',
        },
      ],
    };

void main() {
  testWidgets('la ficha del lote muestra los indicadores y registra la mortalidad', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/lotes/l1') return _json(_detalle(actual: 1000, muertes: 0));
        if (r.method == 'POST' && r.url.path == '/api/lotes/l1/eventos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_detalle(actual: 980, muertes: 20, extra: [
            {
              'id': enviado!['id'], 'fecha': '2026-12-04T12:00:00Z', 'tipo': 'MORTALIDAD', 'cantidad': 20,
              'kg': null, 'datos': {'causa': 'Calor'}, 'observacion': null, 'anulado': false,
              'registradoEn': '2026-12-04T12:00:00Z',
            },
          ]), 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(home: LotePage(sesion: sesion, loteId: 'l1')));
    await tester.pumpAndSettle();
    expect(find.text('1.000'), findsOneWidget);
    expect(find.text('1,66'), findsOneWidget); // conversión
    expect(find.text('2,2 kg'), findsOneWidget);
    expect(find.text('Gana 63,4 g/día'), findsOneWidget);

    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    // No deja sacar más de los que hay.
    await tester.enterText(find.widgetWithText(TextFormField, 'Murieron'), '1001');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('El lote tiene 1.000 aves'), findsOneWidget);
    expect(enviado, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Murieron'), '20');
    await tester.enterText(find.widgetWithText(TextFormField, 'Causa (opcional)'), 'Calor');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(enviado!['tipo'], 'MORTALIDAD');
    expect(enviado!['cantidad'], 20);
    expect(enviado!['datos'], {'causa': 'Calor'});
    expect(enviado!['id'], isNotEmpty);
    expect(find.text('980'), findsOneWidget);
    expect(find.textContaining('20 aves · Calor'), findsOneWidget);
  });

  testWidgets('vende huevos sin pasar de los que hay recogidos', (tester) async {
    Map<String, dynamic>? enviado;
    Map<String, dynamic> postura() {
      final d = _detalle(actual: 100, muertes: 0);
      return {
        ...d,
        'lote': {...d['lote'] as Map, 'especieId': 5, 'especie': 'Gallina ponedora', 'proposito': 'POSTURA'},
        'indicadores': {...d['indicadores'] as Map, 'huevosTotal': 600, 'huevosEnExistencia': 580},
      };
    }

    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/lotes/l1') return _json(postura());
        if (r.method == 'POST' && r.url.path == '/api/lotes/l1/eventos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(postura(), 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: LotePage(sesion: sesion, loteId: 'l1')));
    await tester.pumpAndSettle();
    expect(find.text('580 sin vender'), findsOneWidget);

    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Venta de huevos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Huevos vendidos'), '600');
    await tester.enterText(find.widgetWithText(TextFormField, 'Precio total'), '90');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Hay 580 huevos aptos sin vender'), findsOneWidget);
    expect(enviado, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Huevos vendidos'), '360');
    await tester.enterText(find.widgetWithText(TextFormField, 'Precio total'), '54');
    await tester.enterText(find.widgetWithText(TextFormField, 'Comprador (opcional)'), 'Bodega');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(enviado!['tipo'], 'VENTA_HUEVOS');
    expect(enviado!['cantidad'], 360);
    expect(enviado!['datos'], {'precioUsd': 54, 'comprador': 'Bodega'});
  });

  testWidgets('con los huevos en retiro avisa y no deja venderlos hoy', (tester) async {
    Map<String, dynamic>? enviado;
    final hasta = DateTime.now().add(const Duration(days: 5));
    final hastaIso = '${hasta.year}-${'${hasta.month}'.padLeft(2, '0')}-${'${hasta.day}'.padLeft(2, '0')}';
    final d = _detalle(actual: 100, muertes: 0);
    final detalle = {
      ...d,
      'lote': {
        ...d['lote'] as Map, 'especieId': 5, 'especie': 'Gallina ponedora', 'proposito': 'POSTURA',
        'retiroHuevoHasta': hastaIso,
      },
      'indicadores': {...d['indicadores'] as Map, 'huevosTotal': 900, 'huevosEnExistencia': 300, 'huevosEnRetiro': 400},
    };
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/lotes/l1') return _json(detalle);
        if (r.method == 'POST') enviado = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: LotePage(sesion: sesion, loteId: 'l1')));
    await tester.pumpAndSettle();
    final fecha = '${'${hasta.day}'.padLeft(2, '0')}/${'${hasta.month}'.padLeft(2, '0')}/${hasta.year}';
    expect(find.textContaining('Huevos en retiro hasta el $fecha', findRichText: true), findsOneWidget);
    expect(find.text('400 de retiro (descartados)'), findsOneWidget);
    expect(find.text('300 sin vender'), findsOneWidget);

    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Venta de huevos'));
    await tester.pumpAndSettle();
    expect(find.text('En retiro hasta el $fecha: hasta entonces no se venden'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Huevos vendidos'), '30');
    await tester.enterText(find.widgetWithText(TextFormField, 'Precio total'), '5');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Los huevos están en retiro hasta el $fecha: no se pueden vender para consumo'), findsOneWidget);
    expect(enviado, isNull);
  });

  testWidgets('la ficha del lote muestra el costo y el resultado', (tester) async {
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path == '/api/lotes/l1') {
          return _json({
            ..._detalle(actual: 300, muertes: 0),
            'economia': {
              'compraUsd': 400, 'gastosUsd': 600,
              'gastosPorCategoria': [
                {'categoria': 'ALIMENTO', 'etiqueta': 'Alimento y suplementos', 'usd': 600},
              ],
              'sanidadUsd': 0, 'costoTotalUsd': 1000, 'costoPorAnimalUsd': 2, 'costoKgUsd': 0.98,
              'ventasUsd': 840, 'precioKgUsd': 2, 'valorEnPieUsd': 1200, 'resultadoUsd': 1040,
              'avisos': ['Una venta no tiene precio'],
            },
          });
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: LotePage(sesion: sesion, loteId: 'l1')));
    await tester.pumpAndSettle();

    expect(find.text('Costo y resultado'), findsOneWidget);
    expect(find.text('Ganancia posible'), findsOneWidget);
    expect(find.text('+1.040,00 USD'), findsOneWidget);
    expect(find.text('1.200,00 USD'), findsOneWidget); // vale en pie
    expect(find.text('Alimento y suplementos'), findsOneWidget);
    expect(find.text('0,98 USD/kg'), findsOneWidget);
    expect(find.text('Una venta no tiene precio'), findsOneWidget);
  });
}
