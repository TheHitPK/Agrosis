import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Marcador ArUco DICT_4X4_50 id 0 (borde negro incluido), fila por fila, 1 = negro.
/// Tiene que coincidir con `ia/app/medicion.py` (DICCIONARIO_ARUCO, ID_MARCADOR).
const marcadorReferencia = ['111111', '101001', '110101', '111001', '111011', '111111'];

/// Lado impreso del marcador. Tiene que coincidir con LADO_MARCADOR_CM del servicio de IA.
const ladoMarcadorCm = 18.0;

const _cm = PdfPageFormat.cm;

/// Hoja carta con la tarjeta de referencia: el marcador de 18 cm que le da la escala a la foto.
Future<Uint8List> generarPdfTarjeta() async {
  final tema = pw.ThemeData.withFont(
    base: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Regular.ttf')),
    bold: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Bold.ttf')),
  );
  final doc = pw.Document(title: 'Tarjeta de referencia · Agrosis', author: 'Agrosis', theme: tema);
  const celda = ladoMarcadorCm / 6 * _cm;

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.symmetric(horizontal: 1.5 * _cm, vertical: 1.2 * _cm),
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text('Tarjeta de referencia para estimar el peso',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('Imprime al 100 % (tamaño real), sin "ajustar a la página".',
            style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 0.8 * _cm),
        // El marcador, con su margen blanco alrededor (lo necesita el detector).
        pw.Column(children: [
          for (final fila in marcadorReferencia)
            pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
              for (final bit in fila.split(''))
                pw.Container(width: celda, height: celda, color: bit == '1' ? PdfColors.black : PdfColors.white),
            ]),
        ]),
        pw.SizedBox(height: 0.8 * _cm),
        pw.Text('Comprueba con una regla: esta línea mide 10 cm.', style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 4),
        pw.Container(
          width: 10 * _cm,
          height: 8,
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              left: pw.BorderSide(width: 1.2),
              right: pw.BorderSide(width: 1.2),
              bottom: pw.BorderSide(width: 1.2),
            ),
          ),
        ),
        pw.SizedBox(height: 0.6 * _cm),
        pw.Text(
          'Pégala sobre un cartón o tabla rígida. Al tomar la foto, sostenla plana contra el costado del '
          'animal (o justo a su lado), mirando a la cámara. El cuadro negro mide 18 cm.',
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 10),
        ),
      ],
    ),
  ));
  return doc.save();
}

Future<void> imprimirTarjeta() => Printing.layoutPdf(
      name: 'Tarjeta de referencia Agrosis',
      format: PdfPageFormat.letter,
      // Sin escalar: la tarjeta tiene que salir en tamaño real.
      usePrinterSettings: false,
      onLayout: (_) => generarPdfTarjeta(),
    );
