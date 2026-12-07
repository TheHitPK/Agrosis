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

Map<String, dynamic> _animal(int n) => {
      'id': 'a$n', 'establecimientoId': 'f1', 'identificacion': 'N-${n.toString().padLeft(3, '0')}', 'nombre': null,
      'sexo': 'H', 'especieId': 1, 'raza': null, 'categoria': 'NOVILLA', 'categoriaEtiqueta': 'Novilla',
      'edadMeses': 20, 'rodeo': null, 'estado': 'ACTIVO', 'pesoActualKg': 380, 'fechaUltimoPeso': null,
      'estadoReproductivo': null, 'retiroCarneHasta': null, 'condicionCorporal': null, 'fotoId': null,
    };

void main() {
  testWidgets('el hato llega por páginas y la búsqueda se hace en el servidor', (tester) async {
    final todos = [for (var i = 1; i <= 130; i++) _animal(i)];
    final pedidos = <Uri>[];
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path != '/api/establecimientos/f1/animales/pagina') return http.Response('no', 404);
        pedidos.add(r.url);
        final q = r.url.queryParameters['q'] ?? '';
        final desde = int.parse(r.url.queryParameters['desde']!);
        final tamano = int.parse(r.url.queryParameters['tamano']!);
        final filtrados = todos.where((a) => (a['identificacion'] as String).contains(q.toUpperCase())).toList();
        return _json({
          'animales': filtrados.skip(desde).take(tamano).toList(),
          'desde': desde, 'total': filtrados.length, 'activos': 130, 'prenadas': 4, 'porCategoria': {'Novilla': 130},
        });
      }),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.consulta, clienteId: 'c1', clienteNombre: 'Hato',
      );
    await sesion.offline.usar('u1');
    addTearDown(sesion.offline.dispose);

    await tester.binding.setSurfaceSize(const Size(600, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EstablecimientoPage(sesion: sesion, establecimiento: const Establecimiento(id: 'f1', nombre: 'La Grande')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('130'), findsOneWidget); // totales de la finca, no de la página
    expect(find.text('Novilla 130'), findsOneWidget);
    final lista = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Mostrar más (30 restantes)'), 500, scrollable: lista);
    await tester.tap(find.text('Mostrar más (30 restantes)'));
    await tester.pumpAndSettle();
    expect(pedidos.last.queryParameters['desde'], '100');
    expect(find.textContaining('Mostrar más'), findsNothing);

    // La búsqueda espera a que se deje de escribir y va al servidor.
    await tester.scrollUntilVisible(find.byType(TextField), -500, scrollable: lista);
    await tester.enterText(find.byType(TextField), 'n-12');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(pedidos.last.queryParameters['q'], 'n-12');
    expect(pedidos.last.queryParameters['desde'], '0');
    expect(find.text('N-120'), findsOneWidget);
    expect(find.text('N-012'), findsNothing);
    expect(find.text('N-001'), findsNothing);
    expect(find.textContaining('Mostrar más'), findsNothing);
  });
}
