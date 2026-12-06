import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/activos/activos_page.dart';
import 'package:agro_app/features/activos/modelos.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _tractor({double litros30 = 0}) => {
      'id': 'a1', 'nombre': 'Tractor 2', 'tipo': 'TRACTOR', 'marca': 'John Deere', 'modelo': '5075E', 'serial': null,
      'anio': 2019, 'fechaAdquisicion': null, 'valorUsd': 38000, 'medidor': 'HORAS', 'lecturaInicial': 1200,
      'servicioCada': 250, 'servicioCadaDias': null, 'activo': true, 'observacion': null,
      'estado': 'OPERATIVO', 'fallaDesde': null, 'falla': null, 'lecturaActual': 1440, 'ultimoServicio': null,
      'proximoServicioLectura': 1450, 'proximoServicioFecha': null, 'servicio': 'PRONTO', 'uso30': 240,
      'litros30': litros30, 'consumo': litros30 > 0 ? litros30 / 240 : null,
      'alquiladoA': 'Hacienda El Vecino', 'alquiladoHasta': null,
    };

Map<String, dynamic> _bomba() => {
      'id': 'a2', 'nombre': 'Motobomba', 'tipo': 'BOMBA', 'marca': null, 'modelo': null, 'serial': null,
      'anio': null, 'fechaAdquisicion': null, 'valorUsd': null, 'medidor': 'NINGUNO', 'lecturaInicial': 0,
      'servicioCada': null, 'servicioCadaDias': null, 'activo': true, 'observacion': null,
      'estado': 'EN_REPARACION', 'fallaDesde': '2026-12-01T12:00:00Z', 'falla': 'No arranca', 'lecturaActual': null,
      'ultimoServicio': null, 'proximoServicioLectura': null, 'proximoServicioFecha': null, 'servicio': 'SIN_PLAN',
      'uso30': null, 'litros30': 0, 'consumo': null, 'alquiladoA': null, 'alquiladoHasta': null,
    };

Map<String, dynamic> _detalle({required double litros30, bool conCarga = false}) => {
      'activo': _tractor(litros30: litros30),
      'registros': [
        if (conCarga)
          {'id': 'r2', 'tipo': 'COMBUSTIBLE', 'fecha': '2026-12-05T12:00:00Z', 'lectura': null, 'litros': 60,
            'descripcion': null, 'anulado': false, 'motivoAnulacion': null},
        {'id': 'r1', 'tipo': 'USO', 'fecha': '2026-12-03T12:00:00Z', 'lectura': 1440, 'litros': null,
          'descripcion': 'Rastra potrero 3', 'anulado': false, 'motivoAnulacion': null},
      ],
      'alquileres': <Object>[],
    };

void main() {
  test('el próximo servicio se describe con lo que falta', () {
    final a = Activo.desdeJson(_tractor());
    expect(a.detalle, 'John Deere 5075E · 2019');
    expect(a.proximoServicioTexto, 'faltan 10 h');
  });

  testWidgets('lista la maquinaria, registra combustible y muestra los alquileres', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (r.method == 'GET' && ruta == '/api/establecimientos/f1/activos') {
          return _json({'activos': [_bomba(), _tractor()], 'enReparacion': 1, 'servicioVencido': 0, 'servicioPronto': 1});
        }
        if (r.method == 'GET' && ruta == '/api/activos/a1') return _json(_detalle(litros30: 0));
        if (r.method == 'POST' && ruta == '/api/activos/a1/registros') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_detalle(litros30: 60, conCarga: true), 201);
        }
        if (r.method == 'GET' && ruta == '/api/establecimientos/f1/alquileres') {
          return _json({
            'alquileres': [
              {'id': 'q1', 'sentido': 'DADO', 'objeto': 'MAQUINARIA', 'activoId': 'a1', 'potreroId': null,
                'bien': 'Tractor 2', 'contactoId': 'c1', 'contraparte': 'Hacienda El Vecino',
                'descripcion': 'Tractor con operador', 'modalidad': 'HORA', 'tarifaUsd': 35, 'cantidad': 1,
                'inicio': '2026-11-30', 'fin': null, 'observacion': null, 'estado': 'VIGENTE', 'motivoAnulacion': null,
                'periodos': null, 'devengadoUsd': 280, 'pagadoUsd': 200, 'saldoUsd': 80},
            ],
            'porCobrarUsd': 80, 'porPagarUsd': 0,
          });
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1600));
    await tester.pumpWidget(MaterialApp(
      home: ActivosPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Trinidad')),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 en reparación'), findsOneWidget);
    expect(find.text('Servicio pronto'), findsOneWidget);
    expect(find.textContaining('alquilado a Hacienda El Vecino'), findsOneWidget);

    // Ficha del tractor → registrar 60 l de gasoil.
    await tester.tap(find.text('Tractor 2'));
    await tester.pumpAndSettle();
    expect(find.text('faltan 10 h'), findsOneWidget);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Combustible'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Litros'), '60');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(enviado!['tipo'], 'COMBUSTIBLE');
    expect(enviado!['litros'], 60);
    expect(enviado!['id'], isNotEmpty);
    expect(find.text('60 l'), findsOneWidget); // tarjeta de combustible

    // Volver y pasar a los alquileres.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alquileres'));
    await tester.pumpAndSettle();
    expect(find.text('USD 80,00'), findsOneWidget);
    expect(find.text('Por cobrar 80,00'), findsOneWidget);
  });
}
