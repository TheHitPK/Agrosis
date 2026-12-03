import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Una etiqueta de la hoja imprimible (viene de /api/establecimientos/{id}/etiquetas-qr).
class EtiquetaQr {
  const EtiquetaQr({
    required this.animalId,
    required this.identificacion,
    required this.qrUrl,
    this.nombre,
    this.rodeo,
  });

  factory EtiquetaQr.desdeJson(Map<String, dynamic> j) => EtiquetaQr(
        animalId: j['animalId'] as String,
        identificacion: j['identificacion'] as String,
        nombre: j['nombre'] as String?,
        rodeo: j['rodeo'] as String?,
        qrUrl: j['qrUrl'] as String,
      );

  final String animalId;
  final String identificacion;
  final String? nombre;
  final String? rodeo;
  final String qrUrl;
}

const _columnas = 3;
const _filas = 5;
const _margen = 10 * PdfPageFormat.mm;

/// Hoja carta con 15 etiquetas (3 × 5) para papel adhesivo resistente al agua.
/// Cada etiqueta: QR grande, número de arete bien visible y el código por si el QR se daña.
Future<Uint8List> generarPdfEtiquetas(List<EtiquetaQr> etiquetas, {required String finca}) async {
  final tema = pw.ThemeData.withFont(
    base: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Regular.ttf')),
    bold: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Bold.ttf')),
  );
  final doc = pw.Document(title: 'Etiquetas QR · $finca', author: 'Agrosis', theme: tema);
  const formato = PdfPageFormat.letter;
  final ancho = (formato.width - 2 * _margen) / _columnas;
  final alto = (formato.height - 2 * _margen) / _filas;

  for (var i = 0; i < etiquetas.length; i += _columnas * _filas) {
    final pagina = etiquetas.sublist(i, (i + _columnas * _filas).clamp(0, etiquetas.length));
    doc.addPage(pw.Page(
      pageFormat: formato,
      margin: const pw.EdgeInsets.all(_margen),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (var f = 0; f < pagina.length; f += _columnas)
            pw.Row(children: [
              for (final e in pagina.sublist(f, (f + _columnas).clamp(0, pagina.length)))
                _etiqueta(e, finca, ancho, alto),
            ]),
        ],
      ),
    ));
  }
  return doc.save();
}

pw.Widget _etiqueta(EtiquetaQr e, String finca, double ancho, double alto) {
  final lado = alto - 14 * PdfPageFormat.mm;
  return pw.Container(
    width: ancho,
    height: alto,
    padding: const pw.EdgeInsets.all(3 * PdfPageFormat.mm),
    // Línea de corte suave
    decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.4)),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(errorCorrectLevel: pw.BarcodeQRCorrectionLevel.medium),
              data: e.qrUrl,
              width: lado,
              height: lado,
            ),
            pw.SizedBox(width: 2 * PdfPageFormat.mm),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // El número del arete nunca se parte: se achica hasta caber en una línea.
                  pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    child: pw.Text(e.identificacion,
                        style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold), softWrap: false),
                  ),
                  if (e.nombre != null) pw.Text(e.nombre!, style: const pw.TextStyle(fontSize: 9), maxLines: 1),
                  if (e.rodeo != null)
                    pw.Text(e.rodeo!, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700), maxLines: 1),
                ],
              ),
            ),
          ],
        ),
        pw.Spacer(),
        pw.Text(finca, style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700), maxLines: 1),
        // Por si el QR se raya: se puede escribir en el lector de la app.
        pw.Text(_codigo(e.qrUrl), style: const pw.TextStyle(fontSize: 5.5, color: PdfColors.grey700)),
      ],
    ),
  );
}

String _codigo(String url) {
  final i = url.lastIndexOf('/');
  return i < 0 ? url : url.substring(i + 1);
}

/// Abre el diálogo de impresión (en web, el del navegador; también permite guardar como PDF).
Future<void> imprimirEtiquetas(List<EtiquetaQr> etiquetas, {required String finca}) => Printing.layoutPdf(
      name: etiquetas.length == 1 ? 'Etiqueta ${etiquetas.first.identificacion}' : 'Etiquetas QR $finca',
      format: PdfPageFormat.letter,
      onLayout: (_) => generarPdfEtiquetas(etiquetas, finca: finca),
    );
