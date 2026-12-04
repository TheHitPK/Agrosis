import 'dart:convert';

import 'package:agro_app/core/almacen_drift.dart';
import 'package:agro_app/core/api.dart';
import 'package:agro_app/core/offline.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

/// Servidor falso: se le puede cortar la señal y ver qué recibió.
class _Servidor {
  bool conectado = true;
  final recibidos = <Map<String, dynamic>>[];
  int Function(Map<String, dynamic> cuerpo) estado = (_) => 200;

  late final api = ApiClient(
    baseUrl: 'http://api',
    cliente: MockClient((r) async {
      if (!conectado) throw http.ClientException('sin red');
      if (r.method == 'GET') return _json({'ruta': r.url.path, 'n': recibidos.length});
      final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
      final e = estado(cuerpo);
      if (e != 200) return _json({'detail': 'Rechazado ${cuerpo['id']}'}, e);
      recibidos.add(cuerpo);
      return _json({'ok': cuerpo['id']});
    }),
  );
}

void main() {
  for (final (nombre, crear) in [
    ('memoria', () => AlmacenMemoria() as AlmacenLocal),
    ('drift', () => AlmacenDrift(BaseLocal(NativeDatabase.memory())) as AlmacenLocal),
  ]) {
    group('almacén $nombre', () {
      late _Servidor srv;
      late Offline off;

      setUp(() async {
        srv = _Servidor();
        off = Offline(srv.api, crear(), reintento: const Duration(hours: 1));
        await off.usar('u1');
      });

      tearDown(() => off.dispose());

      test('sin señal muestra la última copia y avisa de cuándo es', () async {
        expect(await srv.api.leer('/api/establecimientos'), {'ruta': '/api/establecimientos', 'n': 0});
        srv.conectado = false;
        expect(await srv.api.leer('/api/establecimientos'), {'ruta': '/api/establecimientos', 'n': 0});
        expect(off.sinConexion, isTrue);
        expect(off.copiaDel, isNotNull);
        // Lo que nunca se vio no está.
        await expectLater(srv.api.leer('/api/otra'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 0)));
        // Otro usuario no ve la copia del primero.
        await off.usar('u2');
        await expectLater(srv.api.leer('/api/establecimientos'), throwsA(isA<ApiException>()));
      });

      test('sin señal encola; al volver la señal se envía solo y en orden', () async {
        srv.conectado = false;
        final r1 = await srv.api.enviarConCola('/api/animales/a1/eventos', {'id': 'e1', 'tipo': 'PESADA'},
            descripcion: 'Pesada · V-101 · 450 kg', animalId: 'a1');
        final r2 = await srv.api.enviarConCola('/api/establecimientos/f1/sanidad/aplicaciones', {'loteId': 'l1'},
            descripcion: 'Vacunación · Aftosa · todos los animales');
        expect(r1, isA<EnCola>());
        expect(r2, isA<EnCola>());
        expect(off.porEnviar, 2);
        expect(off.deAnimal('a1').single.descripcion, 'Pesada · V-101 · 450 kg');

        // Cualquier respuesta del servidor indica que volvió la señal y dispara el envío.
        srv.conectado = true;
        await srv.api.leer('/api/establecimientos');
        await pumpEventQueue();
        expect(srv.recibidos.map((c) => c['id'] ?? c['loteId']), ['e1', 'l1']);
        expect(off.porEnviar, 0);
        expect(off.sinConexion, isFalse);
        expect(off.copiaDel, isNull);
      });

      test('lo rechazado queda aparte con el motivo; un error del servidor se reintenta', () async {
        srv.conectado = false;
        for (final id in ['e1', 'e2', 'e3']) {
          await srv.api.enviarConCola('/api/animales/a1/eventos', {'id': id}, descripcion: id, animalId: 'a1');
        }
        srv.conectado = true;
        srv.estado = (c) => switch (c['id']) { 'e1' => 409, 'e2' => 503, _ => 200 };
        await off.sincronizar();
        // e1 rechazado; e2 (servidor caído) corta la ronda: e3 espera para no desordenar.
        expect(off.rechazados.single.error, 'Rechazado e1');
        expect(off.porEnviar, 2);
        expect(srv.recibidos, isEmpty);

        srv.estado = (_) => 200;
        await off.sincronizar();
        expect(srv.recibidos.map((c) => c['id']), ['e2', 'e3']);
        expect(off.cola.single.id, 'e1');
        await off.descartar('e1');
        expect(off.cola, isEmpty);
      });

      test('con señal no encola: devuelve la respuesta, y un rechazo es un error normal', () async {
        final r = await srv.api.enviarConCola('/x', {'id': 'e9'}, descripcion: 'x');
        expect((r as Enviado).respuesta, {'ok': 'e9'});
        srv.estado = (_) => 400;
        await expectLater(srv.api.enviarConCola('/x', {'id': 'e10'}, descripcion: 'x'), throwsA(isA<ApiException>()));
        expect(off.cola, isEmpty);
      });

      test('la cola sobrevive al cierre de sesión y es de cada usuario', () async {
        srv.conectado = false;
        await srv.api.enviarConCola('/x', {'id': 'e1'}, descripcion: 'x');
        await off.salir();
        expect(off.cola, isEmpty);
        await off.usar('u2');
        expect(off.cola, isEmpty);
        await off.usar('u1');
        expect(off.cola.single.id, 'e1');
      });
    });
  }
}
