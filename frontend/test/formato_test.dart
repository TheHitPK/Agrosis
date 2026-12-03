import 'package:agro_app/ui/componentes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('leerNumero', () {
    final casos = <String, double?>{
      '': null,
      '12': 12,
      '0.5': 0.5,
      '0,5': 0.5,
      '12,75': 12.75,
      '1.500': 1500,
      '12.000.000': 12000000,
      '1.234,5': 1234.5,
      '1.5': 1.5,
      '0.500': 0.5,
      ' 25 ': 25,
      'abc': null,
    };
    casos.forEach((entrada, esperado) {
      test('"$entrada" -> $esperado', () => expect(leerNumero(entrada), esperado));
    });
  });

  test('formatearMonto usa 2 decimales y punto de miles', () {
    expect(formatearMonto(284.8), '284,80');
    expect(formatearMonto(1234567), '1.234.567,00');
    expect(formatearMonto(-900.5), '-900,50');
    expect(formatearMonto(0.005), '0,01');
  });
}
