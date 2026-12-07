import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:agro_app/features/produccion/animal_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('el animal dado de alta sin señal abre una ficha local para registrarle eventos', (tester) async {
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async => throw http.ClientException('sin red')),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.operador, clienteId: 'c1', clienteNombre: 'Hato',
      );
    await sesion.offline.usar('u1');

    // Alta sin señal: queda en la cola con el id que generó la app.
    final envio = await api.enviarConCola('/api/establecimientos/f1/animales', {
      'id': 'x1', 'identificacion': 'V-90', 'nombre': 'Lucera', 'sexo': 'H', 'origen': 'COMPRA',
      'fechaIngreso': '2026-12-06', 'pesoKg': 410, 'partosPrevios': 2,
    }, descripcion: 'Alta de V-90');
    expect(envio, isA<EnCola>());

    await tester.binding.setSurfaceSize(const Size(600, 1600));
    await tester.pumpWidget(MaterialApp(
      home: AnimalPage(
        sesion: sesion, animalId: 'x1', establecimiento: const Establecimiento(id: 'f1', nombre: 'La Guía'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Ficha sin enviar'), findsOneWidget);
    expect(find.textContaining('V-90'), findsWidgets);
    expect(find.text('Registrar evento'), findsOneWidget);
    expect(find.byTooltip('Trasladar a otra finca'), findsNothing);

    // El reintento de la cola deja un temporizador: se corta antes de terminar.
    await tester.pumpWidget(const SizedBox());
    sesion.offline.dispose();
  });

  testWidgets('sin alta en cola, el error se muestra como siempre', (tester) async {
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async => throw http.ClientException('sin red')),
    );
    final sesion = Sesion(api, local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.operador, clienteId: 'c1', clienteNombre: 'Hato',
      );
    await sesion.offline.usar('u1');
    addTearDown(sesion.offline.dispose);

    await tester.pumpWidget(MaterialApp(
      home: AnimalPage(
        sesion: sesion, animalId: 'zz', establecimiento: const Establecimiento(id: 'f1', nombre: 'La Guía'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ficha sin enviar'), findsNothing);
    expect(find.text('Reintentar'), findsOneWidget);
  });
}
