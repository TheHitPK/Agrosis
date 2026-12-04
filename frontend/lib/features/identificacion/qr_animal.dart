import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../establecimientos/establecimiento.dart';
import '../produccion/animal_page.dart';
import '../produccion/modelos.dart';
import 'etiquetas_pdf.dart';

final _uuid = RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}');

/// Token de un QR con el que se abrió la app (web); el shell lo consume tras iniciar sesión.
String? qrPendiente;

/// Token del arete a partir de lo leído: la URL completa (`…/#/a/<token>`) o el token solo.
/// Null si no es un QR de Agrosis.
String? extraerTokenQr(String texto) {
  final t = texto.trim();
  final enUrl = RegExp(r'/a/(' + _uuid.pattern + r')').firstMatch(t);
  if (enUrl != null) return enUrl.group(1)!.toLowerCase();
  if (RegExp('^${_uuid.pattern}\$').hasMatch(t)) return t.toLowerCase();
  return null;
}

/// Busca el animal del QR y abre su ficha (aunque sea de otra finca del mismo cliente).
Future<void> abrirAnimalPorQr(BuildContext context, Sesion sesion, String token, {bool reemplazar = false}) async {
  final nav = Navigator.of(context);
  final mensajes = ScaffoldMessenger.of(context);
  try {
    final j = await sesion.api.leer('/api/animales/qr/$token') as Map<String, dynamic>;
    final detalle = AnimalDetalle.desdeJson(j);
    final fincas = await sesion.api.leer('/api/establecimientos') as List<dynamic>;
    final finca = fincas
        .map((f) => Establecimiento.desdeJson(f as Map<String, dynamic>))
        .firstWhere((f) => f.id == detalle.animal.establecimientoId);
    final ruta = MaterialPageRoute<void>(
      builder: (_) => AnimalPage(sesion: sesion, animalId: detalle.animal.id, establecimiento: finca),
    );
    reemplazar ? nav.pushReplacement(ruta) : nav.push(ruta);
  } on ApiException catch (e) {
    mensajes.showSnackBar(SnackBar(content: Text(e.mensaje)));
  } on StateError {
    mensajes.showSnackBar(const SnackBar(content: Text('No tienes acceso a la finca de ese animal.')));
  }
}

/// Lector de QR del arete. Si no hay cámara (escritorio), se puede pegar el código.
class EscanerQrPage extends StatefulWidget {
  const EscanerQrPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<EscanerQrPage> createState() => _EscanerQrPageState();
}

class _EscanerQrPageState extends State<EscanerQrPage> {
  final _camara = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  final _manual = TextEditingController();
  bool _buscando = false;
  String? _aviso;

  @override
  void dispose() {
    _camara.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _leido(String texto) async {
    if (_buscando) return;
    final token = extraerTokenQr(texto);
    if (token == null) {
      setState(() => _aviso = 'Ese código no es de un arete de Agrosis.');
      return;
    }
    setState(() {
      _buscando = true;
      _aviso = null;
    });
    await _camara.stop();
    if (!mounted) return;
    await abrirAnimalPorQr(context, widget.sesion, token, reemplazar: true);
    // Si no se pudo abrir (seguimos aquí), volver a escanear.
    if (mounted) {
      setState(() => _buscando = false);
      await _camara.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escanear arete'),
        actions: [
          IconButton(tooltip: 'Linterna', icon: const Icon(Icons.flashlight_on_outlined), onPressed: _camara.toggleTorch),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _camara,
                  onDetect: (c) {
                    final valor = c.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
                    if (valor != null) _leido(valor);
                  },
                  errorBuilder: (context, error) => Container(
                    color: esquema.surfaceContainerHighest,
                    padding: const EdgeInsets.all(AgroEspacio.l),
                    alignment: Alignment.center,
                    child: const PanelEstado(
                      icono: Icons.no_photography_outlined,
                      titulo: 'No hay cámara disponible',
                      texto: 'Permite el acceso a la cámara, o escribe abajo el código impreso bajo el QR.',
                    ),
                  ),
                ),
                // Marco guía
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 3),
                        borderRadius: BorderRadius.circular(AgroEspacio.radio),
                      ),
                    ),
                  ),
                ),
                if (_buscando) const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AgroEspacio.m),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_aviso != null) ...[
                    MensajeError(_aviso!),
                    const SizedBox(height: AgroEspacio.s),
                  ],
                  TextField(
                    controller: _manual,
                    decoration: InputDecoration(
                      labelText: 'O pega el código del arete',
                      suffixIcon: IconButton(
                        tooltip: 'Buscar',
                        icon: const Icon(Icons.arrow_forward),
                        onPressed: () => _leido(_manual.text),
                      ),
                    ),
                    onSubmitted: _leido,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// QR del animal en pantalla, con la opción de imprimir su etiqueta.
Future<void> mostrarQrAnimal(BuildContext context, {required AnimalDetalle detalle, required String finca}) {
  final a = detalle.animal;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('QR de ${a.identificacion}'),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fondo blanco siempre: los lectores necesitan contraste, también en modo oscuro.
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(AgroEspacio.s),
              child: QrImageView(
                data: detalle.qrUrl!,
                size: 240,
                backgroundColor: Colors.white,
                semanticsLabel: 'Código QR de ${a.identificacion}',
              ),
            ),
            const SizedBox(height: AgroEspacio.m),
            Text(
              'Al escanearlo con la app (o con la cámara del teléfono) se abre esta ficha. '
              'Solo lo ven usuarios de tu cuenta.',
              style: Theme.of(ctx).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
          onPressed: () => imprimirEtiquetas([
            EtiquetaQr(
              animalId: a.id,
              identificacion: a.identificacion,
              nombre: a.nombre,
              rodeo: a.rodeo?.nombre,
              qrUrl: detalle.qrUrl!,
            ),
          ], finca: finca),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir etiqueta'),
        ),
      ],
    ),
  );
}

/// Elegir qué etiquetas imprimir (todo el hato o un rodeo) y mandar la hoja a la impresora.
Future<void> imprimirHojaEtiquetas(BuildContext context, {required ApiClient api, required Establecimiento finca}) async {
  final List<Rodeo> rodeos;
  try {
    rodeos = [
      for (final r in await api.get('/api/establecimientos/${finca.id}/rodeos') as List<dynamic>)
        Rodeo.desdeJson(r as Map<String, dynamic>),
    ];
  } on ApiException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    return;
  }
  if (!context.mounted) return;

  // '' = todos; si no, el id del rodeo.
  final eleccion = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(AgroEspacio.m, 0, AgroEspacio.m, AgroEspacio.s),
            child: Text('Hoja de etiquetas QR · 15 por hoja carta (papel adhesivo)'),
          ),
          ListTile(
            leading: const Icon(Icons.select_all),
            title: const Text('Todos los animales activos'),
            onTap: () => Navigator.pop(ctx, ''),
          ),
          for (final r in rodeos)
            ListTile(
              leading: const Icon(Icons.groups_2_outlined),
              title: Text('Rodeo ${r.nombre}'),
              onTap: () => Navigator.pop(ctx, r.id),
            ),
        ],
      ),
    ),
  );
  if (eleccion == null || !context.mounted) return;

  try {
    final lista = await api.get('/api/establecimientos/${finca.id}/etiquetas-qr'
        '${eleccion.isEmpty ? '' : '?rodeoId=$eleccion'}') as List<dynamic>;
    final etiquetas = [for (final e in lista) EtiquetaQr.desdeJson(e as Map<String, dynamic>)];
    if (etiquetas.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No hay animales activos ahí.')));
      }
      return;
    }
    await imprimirEtiquetas(etiquetas, finca: finca.nombre);
  } on ApiException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
  }
}
