import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:agro_app/core/sesion.dart';
import 'package:agro_app/features/usuarios/usuarios_page.dart';
import 'package:agro_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

class _AlmacenFalso extends FlutterSecureStorage {
  final datos = <String, String>{};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      value == null ? datos.remove(key) : datos[key] = value;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      datos[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      datos.remove(key);
}

Map<String, dynamic> _sesion(String token, {required bool temporal}) => {
      'token': token,
      'usuario': {'id': 'u2', 'nombre': 'Juan', 'email': 'juan@x.ve', 'rol': 'OPERADOR', 'debeCambiarClave': temporal},
      'cliente': {'id': 'c1', 'nombre': 'Hato La Esperanza'},
    };

void main() {
  testWidgets('el admin invita a un operador a una finca y ve la clave temporal', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.method == 'GET' && r.url.path == '/api/usuarios') {
          return _json([
            {'id': 'u1', 'nombre': 'Titular', 'email': 'yo@x.ve', 'rol': 'ADMIN', 'activo': true, 'establecimientoIds': []},
          ]);
        }
        if (r.url.path == '/api/establecimientos') {
          return _json([
            {'id': 'f1', 'nombre': 'La Uno'},
            {'id': 'f2', 'nombre': 'La Dos'},
          ]);
        }
        if (r.method == 'POST' && r.url.path == '/api/usuarios') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({
            'usuario': {
              'id': 'u2', 'nombre': 'Juan', 'email': 'juan@x.ve', 'rol': 'OPERADOR', 'activo': true,
              'debeCambiarClave': true, 'establecimientoIds': ['f2'],
            },
            'claveTemporal': 'Ab3dEf7hJk',
          }, 201);
        }
        return http.Response('no', 404);
      }),
    );
    final sesion = Sesion(api, almacen: _AlmacenFalso(), local: AlmacenMemoria())
      ..perfil = const Perfil(
        usuarioId: 'u1', nombre: 'Titular', email: 'yo@x.ve', rol: Rol.admin, clienteId: 'c1', clienteNombre: 'Hato',
      );

    await tester.binding.setSurfaceSize(const Size(500, 1200));
    await tester.pumpWidget(MaterialApp(home: UsuariosPage(sesion: sesion)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Por ahora solo estás tú'), findsOneWidget);

    await tester.tap(find.text('Invitar usuario'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nombre'), 'Juan');
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'juan@x.ve');

    // Sin finca no deja invitar.
    await tester.tap(find.text('Invitar'));
    await tester.pumpAndSettle();
    expect(find.text('Marca al menos una finca.'), findsOneWidget);

    await tester.tap(find.text('La Dos'));
    await tester.tap(find.text('Invitar'));
    await tester.pumpAndSettle();
    expect(enviado, {'nombre': 'Juan', 'email': 'juan@x.ve', 'rol': 'OPERADOR', 'establecimientoIds': ['f2']});
    expect(find.text('Ab3dEf7hJk'), findsOneWidget);
    expect(find.textContaining('no se vuelve a mostrar'), findsOneWidget);
  });

  testWidgets('con clave temporal pide una nueva antes de entrar', (tester) async {
    Map<String, dynamic>? cambio;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path == '/api/auth/login') return _json(_sesion('t1', temporal: true));
        if (r.url.path == '/api/auth/clave') {
          expect(r.headers['Authorization'], 'Bearer t1');
          cambio = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_sesion('t2', temporal: false));
        }
        if (r.url.path == '/api/establecimientos') return _json([]);
        return http.Response('no', 404);
      }),
    );
    final almacen = _AlmacenFalso();
    final sesion = Sesion(api, almacen: almacen, local: AlmacenMemoria());
    await sesion.iniciar('juan@x.ve', 'Ab3dEf7hJk');

    await tester.binding.setSurfaceSize(const Size(500, 1200));
    await tester.pumpWidget(AgroApp(sesion: sesion));
    await tester.pumpAndSettle();
    expect(find.text('Elige tu contraseña'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Clave temporal'), 'Ab3dEf7hJk');
    await tester.enterText(find.widgetWithText(TextFormField, 'Contraseña nueva'), 'mi-clave-1');
    await tester.enterText(find.widgetWithText(TextFormField, 'Repite la contraseña nueva'), 'otra-cosa');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(find.text('No coincide'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Repite la contraseña nueva'), 'mi-clave-1');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(cambio, {'actual': 'Ab3dEf7hJk', 'nueva': 'mi-clave-1'});
    expect(almacen.datos['agro.token'], 't2');
    expect(find.text('Elige tu contraseña'), findsNothing);
    expect(find.text('Establecimientos'), findsOneWidget);
  });
}
