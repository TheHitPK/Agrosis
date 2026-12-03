import 'package:agro_app/features/identificacion/etiquetas_pdf.dart';
import 'package:agro_app/features/identificacion/qr_animal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // rootBundle para las fuentes del PDF
  const token = '3f2a1c9e-8b7d-4e6f-a5b4-c3d2e1f0a9b8';

  group('extraerTokenQr', () {
    test('lee la URL completa del arete', () {
      expect(extraerTokenQr('https://app.agrosis.ve/#/a/$token'), token);
      expect(extraerTokenQr('http://localhost:5600/#/a/$token'), token);
    });

    test('acepta el código escrito a mano, con espacios y en mayúsculas', () {
      expect(extraerTokenQr('  ${token.toUpperCase()} '), token);
    });

    test('el fragmento de la URL con que abre la web', () {
      expect(extraerTokenQr('/a/$token'), token);
      expect(extraerTokenQr(''), isNull);
      expect(extraerTokenQr('/'), isNull);
    });

    test('rechaza QR que no son de Agrosis', () {
      expect(extraerTokenQr('https://otra.com/producto/123'), isNull);
      expect(extraerTokenQr('V-102'), isNull);
    });
  });

  test('la hoja de etiquetas genera un PDF de varias páginas', () async {
    final etiquetas = [
      for (var i = 0; i < 17; i++)
        EtiquetaQr(animalId: '$i', identificacion: 'V-$i', nombre: 'Paloña', rodeo: 'Cría', qrUrl: '/#/a/$token'),
    ];
    final pdf = await generarPdfEtiquetas(etiquetas, finca: 'Hato La Esperanza');
    final texto = String.fromCharCodes(pdf);
    expect(texto.startsWith('%PDF'), isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(texto).length, 2); // 15 + 2
  });
}
