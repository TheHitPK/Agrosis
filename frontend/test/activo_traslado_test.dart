import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/activos/activo_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _detalle() => {
      'activo': {
        'id': 'a1', 'nombre': 'Bomba', 'tipo': 'BOMBA', 'marca': null, 'modelo': null, 'serial': null, 'anio': null,
        'fechaAdquisicion': '2023-12-07', 'valorUsd': 10000, 'medidor': 'NINGUNO', 'lecturaInicial': 0,
        'servicioCada': null, 'servicioCadaDias': null, 'activo': true, 'observacion': null, 'estado': 'OPERATIVO',
        'fallaDesde': null, 'falla': null, 'lecturaActual': null, 'ultimoServicio': null,
        'proximoServicioLectura': null, 'proximoServicioFecha': null, 'servicio': 'SIN_PLAN', 'uso30': null,
        'litros30': 0, 'consumo': null, 'alquiladoA': null, 'alquiladoHasta': null, 'vidaUtilAnios': 9,
        'valorResidualUsd': 1000, 'depreciacionAnualUsd': 1000, 'depreciacionAcumuladaUsd': 3000,
        'valorLibrosUsd': 7000, 'establecimientoId': 'f1',
      },
      'registros': [
        {
          'id': 'r1', 'tipo': 'TRASLADO', 'fecha': '2026-12-01T12:00:00Z', 'lectura': null, 'litros': null,
          'descripcion': 'De La Tres a La Uno', 'anulado': false, 'motivoAnulacion': null,
        },
      ],
      'alquileres': [],
      'gastos': null,
    };

void main() {
  testWidgets('la ficha muestra la depreciación y traslada el activo a otra finca', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/activos/a1') return _json(_detalle());
        if (r.method == 'GET' && r.url.path == '/api/establecimientos') {
          return _json([
            {'id': 'f1', 'nombre': 'La Uno'},
            {'id': 'f2', 'nombre': 'La Dos'},
          ]);
        }
        if (r.method == 'POST' && r.url.path == '/api/activos/a1/traslado') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_detalle());
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );
    await tester.binding.setSurfaceSize(const Size(600, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => ActivoPage(sesion: sesion, activoId: 'a1'))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('En libros USD 7.000,00', findRichText: true), findsOneWidget);
    // El traslado queda en la bitácora y no se anula desde ahí.
    expect(find.textContaining('De La Tres a La Uno'), findsOneWidget);
    expect(find.byTooltip('Anular este registro'), findsNothing);

    await tester.tap(find.byTooltip('Trasladar a otra finca'));
    await tester.pumpAndSettle();
    expect(find.text('La Uno'), findsNothing); // la finca actual no se ofrece
    await tester.tap(find.text('La Dos'));
    await tester.pumpAndSettle();
    expect(enviado, {'establecimientoId': 'f2'});
    expect(find.text('abrir'), findsOneWidget); // volvió a la lista
    expect(find.text('Bomba pasó a La Dos'), findsOneWidget);
  });
}
