import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/lotes/lote_page.dart';
import 'package:agro_app/features/lotes/modelos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _patio({List<Map<String, dynamic>> incubaciones = const [], int apartados = 10}) => {
      'lote': {
        'id': 'l1', 'establecimientoId': 'f1', 'codigo': 'PATIO', 'especieId': 5, 'especie': 'Gallina ponedora',
        'raza': null, 'proposito': 'PATIO', 'ubicacion': null, 'estado': 'ACTIVO',
        'fechaIngreso': '2026-09-01T12:00:00Z', 'fechaCierre': null, 'edadDias': 300, 'cantidadInicial': 12,
        'cantidadActual': 12, 'muertes': 0, 'mortalidadPct': 0, 'pesoPromedioKg': null,
        'fechaUltimoPeso': null, 'retiroCarneHasta': null,
      },
      'edadIngresoDias': 200,
      'indicadores': {
        'mortalidadPct': 0, 'conversion': null, 'gananciaDiariaG': null, 'posturaPct': 45.5,
        'huevosTotal': 16, 'huevos7Dias': 35, 'alimentoKg': 0, 'consumoGDia': null, 'descartes': 0,
        'vendidos': 0, 'kgVendidos': 0, 'machos': 1, 'hembras': 11, 'huevosIncubables': apartados,
        'nacimientoPct': null,
      },
      'eventos': [
        {
          'id': 'e0', 'fecha': '2026-09-01T12:00:00Z', 'tipo': 'INGRESO', 'cantidad': 12, 'kg': null,
          'datos': {'machos': 1}, 'observacion': null, 'anulado': false, 'registradoEn': '2026-09-01T12:00:00Z',
        },
      ],
      'incubaciones': incubaciones,
    };

void main() {
  test('propósitos por especie', () {
    expect(PropositoLote.para(5), contains(PropositoLote.patio));
    expect(PropositoLote.para(6), [PropositoLote.engorde, PropositoLote.levante, PropositoLote.reproductoras,
        PropositoLote.patio]);
    expect(PropositoLote.para(2), [PropositoLote.engorde, PropositoLote.levante]);
    expect(PropositoLote.patio.conGallos && PropositoLote.patio.ponedor, isTrue);
    expect(diasIncubacion(7), 28);
  });

  testWidgets('el patio pone huevos bajo la clueca y los pollitos se quedan en el lote', (tester) async {
    final enviados = <Map<String, dynamic>>[];
    final enCurso = {
      'id': 'inc1', 'fecha': '2026-11-18T12:00:00Z', 'metodo': 'CLUECA', 'huevos': 10, 'comprados': false,
      'eclosionProbable': '2026-12-09', 'eclosionId': null, 'fechaEclosion': null, 'nacidos': null,
      'infertiles': null, 'nacimientoPct': null, 'fertilidadPct': null, 'loteId': null, 'loteCodigo': null,
      'vendidos': false,
    };
    var detalle = _patio();
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/lotes/l1') return _json(detalle);
        if (r.method == 'POST' && r.url.path == '/api/lotes/l1/eventos') {
          enviados.add(jsonDecode(r.body) as Map<String, dynamic>);
          detalle = _patio(incubaciones: [enCurso], apartados: 0);
          return _json(detalle, 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1600));
    await tester.pumpWidget(MaterialApp(home: LotePage(sesion: sesion, loteId: 'l1')));
    await tester.pumpAndSettle();
    expect(find.text('Gallos'), findsOneWidget);
    expect(find.textContaining('11 hembras'), findsOneWidget);
    expect(find.textContaining('10 huevos apartados'), findsOneWidget);

    // Poner a incubar: en el patio la clueca viene elegida; no deja pasar de los apartados.
    await tester.tap(find.text('Poner a incubar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Huevos puestos'), '12');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Hay 10 huevos apartados para incubar'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Huevos puestos'), '10');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(enviados.last['tipo'], 'INCUBACION');
    expect(enviados.last['cantidad'], 10);
    expect(enviados.last['datos'], {'metodo': 'CLUECA'});
    expect(find.textContaining('nacen ~'), findsOneWidget);

    // Nacieron: por defecto se quedan con la clueca en el mismo lote.
    await tester.tap(find.text('Nacieron'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nacidos vivos'), '8');
    await tester.pumpAndSettle();
    expect(find.text('Se quedan en este lote'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(enviados.last['tipo'], 'ECLOSION');
    expect(enviados.last['cantidad'], 8);
    expect(enviados.last['datos'], {'incubacionId': 'inc1', 'loteId': 'l1'});
  });
}
