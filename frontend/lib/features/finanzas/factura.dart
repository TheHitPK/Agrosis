import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'modelos.dart';

/// Foto o PDF de una factura, elegido pero todavía sin subir.
class ArchivoFactura {
  const ArchivoFactura(this.bytes, this.nombre);

  final Uint8List bytes;
  final String nombre;

  bool get esPdf => nombre.toLowerCase().endsWith('.pdf');
}

enum _Origen { camara, galeria, archivo }

/// Pregunta de dónde sale la factura (cámara, galería o un PDF) y la devuelve.
/// Null si se canceló. Los errores se avisan en un SnackBar. Sirve también para
/// otros documentos (la guía de movilización) cambiando los textos.
Future<ArchivoFactura?> elegirFactura(
  BuildContext context, {
  String consejoFoto = 'Sobre una mesa, con buena luz y la factura completa',
  String consejoPdf = 'La factura digital que te mandó el proveedor',
}) async {
  final origen = await showModalBottomSheet<_Origen>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Tomar foto'),
            subtitle: Text(consejoFoto),
            onTap: () => Navigator.pop(ctx, _Origen.camara),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, _Origen.galeria),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('Elegir un PDF'),
            subtitle: Text(consejoPdf),
            onTap: () => Navigator.pop(ctx, _Origen.archivo),
          ),
          const SizedBox(height: AgroEspacio.s),
        ],
      ),
    ),
  );
  if (origen == null) return null;

  try {
    if (origen == _Origen.archivo) {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
      if (f == null) return null;
      final bytes = await f.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        if (context.mounted) _aviso(context, 'El archivo supera los 10 MB.');
        return null;
      }
      return ArchivoFactura(bytes, f.name);
    }
    // 2000 px y calidad 85: se leen los números de la factura y pesa ~500 KB.
    final foto = await ImagePicker().pickImage(
      source: origen == _Origen.camara ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    if (foto == null) return null;
    return ArchivoFactura(await foto.readAsBytes(), foto.name);
  } catch (_) {
    if (context.mounted) _aviso(context, 'No se pudo abrir la cámara o el archivo.');
    return null;
  }
}

/// Sube la factura de un gasto ya registrado y devuelve el gasto actualizado.
Future<Gasto> subirFactura(ApiClient api, String gastoId, ArchivoFactura f) async {
  final j = await api.subir('/api/finanzas/gastos/$gastoId/factura', 'archivo', f.bytes, f.nombre);
  return Gasto.desdeJson(j as Map<String, dynamic>);
}

/// Muestra la factura: la foto con zoom o el PDF (con opción de imprimir o compartir).
class FacturaPage extends StatelessWidget {
  const FacturaPage({super.key, required this.api, required this.gasto});

  final ApiClient api;
  final Gasto gasto;

  @override
  Widget build(BuildContext context) => VisorDocumentoPage(
        api: api,
        archivoId: gasto.facturaId!,
        esPdf: gasto.facturaEsPdf,
        titulo: 'Factura · ${gasto.titulo}',
        nombrePdf: 'factura-${gasto.numeroDocumento ?? gasto.id}.pdf',
      );
}

/// Un documento subido (foto o PDF): la foto con zoom o el PDF con opción de
/// imprimir o compartir. Lo usan la factura y la guía de movilización.
class VisorDocumentoPage extends StatefulWidget {
  const VisorDocumentoPage({
    super.key,
    required this.api,
    required this.archivoId,
    required this.esPdf,
    required this.titulo,
    required this.nombrePdf,
  });

  final ApiClient api;
  final String archivoId;
  final bool esPdf;
  final String titulo;
  final String nombrePdf;

  @override
  State<VisorDocumentoPage> createState() => _VisorDocumentoPageState();
}

class _VisorDocumentoPageState extends State<VisorDocumentoPage> {
  late Future<Uint8List> _carga = widget.api.bytes('/api/archivos/${widget.archivoId}');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo, overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<Uint8List>(
        future: _carga,
        builder: (context, s) {
          if (s.hasError) {
            return PanelEstado(
              icono: Icons.cloud_off_outlined,
              titulo: 'No se pudo abrir el documento',
              texto: s.error is ApiException ? (s.error as ApiException).mensaje : 'Revisa la conexión.',
              accion: FilledButton(
                onPressed: () => setState(() {
                  _carga = widget.api.bytes('/api/archivos/${widget.archivoId}');
                }),
                child: const Text('Reintentar'),
              ),
            );
          }
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (widget.esPdf) {
            return PdfPreview(
              build: (_) async => s.data!,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              pdfFileName: widget.nombrePdf,
            );
          }
          return InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image.memory(s.data!, semanticLabel: widget.titulo)),
          );
        },
      ),
    );
  }
}

void _aviso(BuildContext context, String texto) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
