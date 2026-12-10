import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:agro_app/features/produccion/establecimiento_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _animal(String id, String ident) => {
      'id': id, 'establecimientoId': 'f1', 'identificacion': ident, 'nombre': null, 'sexo': 'H',
      'especieId': 1, 'raza': null, 'categoria': 'NOVILLA', 'categoriaEtiqueta': 'Novilla', 'edadMeses': 20,
      'rodeo': null, 'estado': 'ACTIVO', 'pesoActualKg': 380, 'fechaUltimoPeso': null, 'estadoReproductivo': null,
      'retiroCarneHasta': null, 'condicionCorporal': null, 'fotoId': null,
    };

void main() {
  testWidgets('el alta sin señal queda pendiente en la lista y se envía al volver la señal', (tester) async {
    var conectado = true;
    Map<String, dynamic>? alta;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (!conectado) throw http.ClientException('sin red');
        final ruta = r.url.path;
        if (r.method == 'GET' && ruta == '/api/establecimientos/f1/animales/pagina') {
          final lista = [if (alta != null) _animal(alta!['id'] as String, alta!['identificacion'] as String)];
          return _json({'animales': lista, 'desde': 0, 'total': lista.length, 'activos': lista.length,
            'prenadas': 0, 'porCategoria': {if (lista.isNotEmpty) 'Novilla': 1}});
        }
        if (r.method == 'GET' && (ruta == '/api/razas' || ruta == '/api/establecimientos/f1/rodeos')) return _json([]);
        if (r.method == 'POST' && ruta == '/api/establecimientos/f1/animales') {
          alta = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({}, 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.operador, clienteId: 'c1', clienteNombre: 'Hato',
      );
    await sesion.offline.usar('u1');
    addTearDown(sesion.offline.dispose);

    await tester.binding.setSurfaceSize(const Size(600, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EstablecimientoPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Guía')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sin animales activos'), findsOneWidget);

    await tester.tap(find.text('Agregar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ganado'));
    await tester.pumpAndSettle();
    conectado = false; // se va la señal con el formulario abierto
    await tester.enterText(find.widgetWithText(TextFormField, 'Identificación'), 'v-77');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // Queda en el teléfono y la lista lo muestra como pendiente.
    expect(alta, isNull);
    expect(sesion.offline.porEnviar, 1);
    expect(find.text('V-77'), findsOneWidget);
    expect(find.text('Alta pendiente: se envía cuando haya señal'), findsOneWidget);

    // Vuelve la señal: se envía con el id que generó la app y la lista trae el animal del servidor.
    conectado = true;
    await sesion.offline.sincronizar();
    await tester.pumpAndSettle();
    expect(alta!['identificacion'], 'V-77');
    expect(alta!['id'], isNotEmpty);
    expect(sesion.offline.porEnviar, 0);
    expect(find.text('Alta pendiente: se envía cuando haya señal'), findsNothing);
    expect(find.text('V-77'), findsOneWidget);
  });
}
