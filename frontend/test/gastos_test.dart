import 'dart:convert';

import 'package:agro_app/core/api.dart';
import 'package:agro_app/features/establecimientos/establecimiento.dart';
import 'package:agro_app/features/finanzas/gasto_detalle_sheet.dart';
import 'package:agro_app/features/finanzas/modelos.dart';
import 'package:agro_app/features/finanzas/nuevo_gasto_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object cuerpo, [int estado = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), estado, headers: {'content-type': 'application/json'});

Map<String, dynamic> _item(String desc, String cat, double monto,
        {String? destino, String? destinoId, String? destinoNombre, bool igtf = false}) =>
    {
      'linea': 1, 'descripcion': desc, 'categoria': cat, 'categoriaEtiqueta': cat, 'cantidad': 1,
      'precioUnitario': monto, 'alicuotaIva': 0, 'monto': monto, 'montoUsd': monto, 'destino': destino,
      'destinoId': destinoId, 'destinoNombre': destinoNombre, 'esIgtf': igtf,
    };

Map<String, dynamic> _gasto({String? facturaId, String? facturaTipo}) => {
      'id': 'g1', 'fecha': '2026-12-05', 'establecimientoId': 'f1', 'establecimientoNombre': 'La Trinidad',
      'proveedor': null, 'numeroDocumento': 'A-77', 'numeroControl': null, 'moneda': 'USD', 'tasaBcv': null,
      'total': 103, 'totalUsd': 103, 'estado': 'REGISTRADO', 'motivoAnulacion': null, 'observacion': null,
      'creadoEn': '2026-12-05T12:00:00Z', 'baseIgtf': 100, 'facturaId': facturaId, 'facturaTipo': facturaTipo,
      'items': [
        _item('Repuesto', 'MANTENIMIENTO', 100, destino: 'ACTIVO', destinoId: 'a1', destinoNombre: 'Tractor 1'),
        _item('IGTF 3 %', 'IMPUESTOS', 3, destino: 'ACTIVO', destinoId: 'a1', destinoNombre: 'Tractor 1', igtf: true),
      ],
    };

void main() {
  testWidgets('imputa la línea a una máquina y suma el IGTF del pago en divisas', (tester) async {
    Map<String, dynamic>? enviado;
    final api = ApiClient(
      baseUrl: 'http://api',
      cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (ruta == '/api/contactos') return _json([]);
        if (ruta == '/api/finanzas/tasa-reciente') return _json({});
        if (ruta == '/api/establecimientos/f1/rodeos') return _json([{'id': 'r1', 'nombre': 'Ceba', 'activo': true}]);
        if (ruta == '/api/establecimientos/f1/animales') return _json([]);
        if (ruta == '/api/establecimientos/f1/lotes') return _json([]);
        if (ruta == '/api/establecimientos/f1/activos') {
          return _json({
            'activos': [
              {'id': 'a1', 'nombre': 'Tractor 1', 'activo': true},
              {'id': 'a2', 'nombre': 'Tractor viejo', 'activo': false},
            ],
          });
        }
        if (r.method == 'POST' && ruta == '/api/finanzas/gastos') {
          enviado = jsonDecode(r.body) as Map<String, dynamic>;
          return _json(_gasto(), 201);
        }
        return http.Response('no', 404);
      }),
    );

    Gasto? creado;
    // Tamaño de la vista (no solo de la superficie): las hojas se miden con MediaQuery.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => creado = await mostrarNuevoGasto(
              context,
              api: api,
              fincas: const [Establecimiento(id: 'f1', nombre: 'La Trinidad')],
              fincaInicial: 'f1',
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Descripción'), 'Repuesto');
    await tester.enterText(find.widgetWithText(TextFormField, 'Precio unit.'), '100');
    await tester.pumpAndSettle();

    // Imputar a la máquina: la dada de baja no aparece.
    await tester.tap(find.text('Imputar a: toda la finca'));
    await tester.pumpAndSettle();
    expect(find.text('Tractor viejo'), findsNothing);
    await tester.tap(find.text('Tractor 1'));
    await tester.pumpAndSettle();
    expect(find.text('Imputar a: Tractor 1'), findsOneWidget);

    await tester.tap(find.text('Pagado en divisas'));
    await tester.pumpAndSettle();
    expect(find.text(r'Incluye IGTF $ 3,00'), findsOneWidget);
    expect(find.text(r'$ 103,00'), findsOneWidget);

    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();

    final item = (enviado!['items'] as List<dynamic>).single as Map<String, dynamic>;
    expect(item['destino'], 'ACTIVO');
    expect(item['destinoId'], 'a1');
    expect(enviado!['pagoDivisas'], true);
    expect(enviado!.containsKey('baseIgtf'), isFalse); // vacío = todo el total
    expect(creado!.items.last.esIgtf, isTrue);
  });

  testWidgets('el detalle muestra a qué va cada línea, el IGTF y la factura', (tester) async {
    final api = ApiClient(baseUrl: 'http://api', cliente: MockClient((_) async => http.Response('no', 404)));
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => mostrarDetalleGasto(
              context,
              api: api,
              gasto: Gasto.desdeJson(_gasto(facturaId: 'arch1', facturaTipo: 'application/pdf')),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Tractor 1'), findsNWidgets(2));
    expect(find.text(r'Sobre $ 100,00 pagados en divisas'), findsOneWidget);
    expect(find.text('Ver factura'), findsOneWidget);
    expect(find.text('Cambiar la factura'), findsOneWidget);
  });
}
