import 'dart:convert';
import 'dart:typed_data';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/peso_foto/estimar_peso_page.dart';
import 'package:agro_app/features/peso_foto/tarjeta_pdf.dart';
import 'package:agro_app/features/produccion/modelos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const animal = Animal(id: 'a1', identificacion: 'V-101', sexo: Sexo.h, estado: EstadoAnimal.activo, especieId: 1);

  testWidgets('estima con la foto, muestra rango y avisos, y guarda con la estimación', (tester) async {
    Map<String, dynamic>? pesada;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        if (r.url.path == '/api/animales/a1/peso-foto') {
          return _json({
            'id': 'e1', 'pesoKg': 432.0, 'pesoMinKg': 346.0, 'pesoMaxKg': 518.0, 'pesoFormulaKg': 432.0,
            'largoCm': 158.2, 'profundidadCm': 71.4, 'perimetroCm': 189.2, 'altoCm': 130.0,
            'paresCalibracion': 0, 'avisos': ['El animal sale cortado en la foto: el peso puede quedar bajo.'],
            'vistaPrevia': null,
          });
        }
        if (r.url.path == '/api/animales/a1/eventos') {
          pesada = jsonDecode(r.body) as Map<String, dynamic>;
          return _json({'detail': 'Servidor de prueba'}, 400);
        }
        return http.Response('no', 404);
      }),
    );

    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EstimarPesoPage(
        api: api,
        animal: animal,
        elegirFoto: (_) async => (Uint8List.fromList([0xFF, 0xD8, 0xFF]), 'lado.jpg'),
      ),
    ));
    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();

    expect(find.text('≈ 432 kg'), findsOneWidget);
    expect(find.text('Entre 346 kg y 518 kg'), findsOneWidget);
    expect(find.textContaining('sale cortado'), findsOneWidget);
    expect(find.textContaining('Sin calibrar'), findsOneWidget);

    // Corrige el número y guarda: va como PESADA con la estimación.
    await tester.enterText(find.byType(TextField), '440');
    await tester.tap(find.text('Guardar pesaje'));
    await tester.pumpAndSettle();
    expect(pesada!['tipo'], 'PESADA');
    expect(pesada!['pesoKg'], 440);
    expect(pesada!['datos'], {'estimacionId': 'e1'});
    expect(find.text('Servidor de prueba'), findsOneWidget); // el error queda en línea
  });

  testWidgets('foto sin tarjeta: muestra el motivo y deja intentar de nuevo', (tester) async {
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((_) async => _json({'detail': 'No se encontró la tarjeta de referencia.'}, 422)),
    );
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    await tester.pumpWidget(MaterialApp(
      home: EstimarPesoPage(
        api: api,
        animal: animal,
        elegirFoto: (_) async => (Uint8List.fromList([1, 2, 3]), 'x.jpg'),
      ),
    ));
    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();
    expect(find.text('No se encontró la tarjeta de referencia.'), findsOneWidget);
    expect(find.text('Tomar foto'), findsOneWidget);
  });

  test('la tarjeta de referencia es una página con el marcador de 6×6', () async {
    expect(marcadorReferencia, hasLength(6));
    expect(marcadorReferencia.every((f) => f.length == 6), isTrue);
    final pdf = await generarPdfTarjeta();
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
  });
}
