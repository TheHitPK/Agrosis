
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../ui/tema.dart';
import '../produccion/modelos.dart';

/// Caché en memoria de las fotos ya descargadas. Un archivo nunca cambia
/// (otra foto = otro id), así que no hace falta invalidar nada.
final _cache = _CacheFotos(60);

class _CacheFotos {
  _CacheFotos(this.maximo);

  final int maximo;
  final _mapa = <String, Future<Uint8List>>{}; // LinkedHashMap: conserva el orden de uso

  Future<Uint8List> obtener(String clave, Future<Uint8List> Function() descargar) {
    final existente = _mapa.remove(clave);
    if (existente != null) {
      _mapa[clave] = existente; // al final = usado recientemente
      return existente;
    }
    final nuevo = descargar();
    _mapa[clave] = nuevo;
    nuevo.catchError((Object _) {
      _mapa.remove(clave); // si falló, que se pueda reintentar
      return Uint8List(0);
    });
    while (_mapa.length > maximo) {
      _mapa.remove(_mapa.keys.first);
    }
    return nuevo;
  }
}

/// Foto del animal (o el ícono de su sexo si no tiene). Con [miniatura] baja la versión de 320 px.
class FotoAnimal extends StatelessWidget {
  const FotoAnimal({
    super.key,
    required this.api,
    required this.animal,
    this.miniatura = true,
    this.tamano = 40,
    this.radio,
  });

  final ApiClient api;
  final Animal animal;
  final bool miniatura;
  final double tamano;

  /// Null = círculo.
  final double? radio;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final forma = radio == null ? null : BorderRadius.circular(radio!);
    Widget caja({bool conIcono = true}) => Container(
          width: tamano,
          height: tamano,
          decoration: BoxDecoration(
            color: esquema.primary.withValues(alpha: 0.12),
            shape: radio == null ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: forma,
          ),
          child: conIcono
              ? Icon(animal.sexo.icono,
                  size: (tamano * 0.5).clamp(16, 56), color: esquema.primary, semanticLabel: animal.sexo.etiqueta)
              : null,
        );
    final id = animal.fotoId;
    if (id == null) return caja();

    final ruta = '/api/archivos/$id${miniatura ? '?miniatura=true' : ''}';
    return FutureBuilder<Uint8List>(
      future: _cache.obtener(ruta, () => api.bytes(ruta)),
      builder: (context, s) {
        final bytes = s.data;
        // Cargando: caja lisa (sin el ícono, para que no "salte" a la foto). Error: ícono.
        if (bytes == null || bytes.isEmpty) return caja(conIcono: s.hasError || bytes != null);
        final img = Image.memory(
          bytes,
          width: tamano,
          height: tamano,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          semanticLabel: 'Foto de ${animal.identificacion}',
          errorBuilder: (_, _, _) => caja(),
        );
        return radio == null
            ? ClipOval(child: img)
            : ClipRRect(borderRadius: forma!, child: img);
      },
    );
  }
}

/// Foto grande para la ficha: toca para verla completa; botón para cambiarla.
class CabeceraFoto extends StatelessWidget {
  const CabeceraFoto({super.key, required this.api, required this.animal, this.alCambiar});

  final ApiClient api;
  final Animal animal;
  final VoidCallback? alCambiar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final tiene = animal.fotoId != null;
    if (!tiene && alCambiar == null) return const SizedBox.shrink();
    // Sin foto: una franja que invita a tomarla (texto y botón uno debajo del otro, sin solaparse).
    if (!tiene) {
      return Container(
        padding: const EdgeInsets.all(AgroEspacio.m),
        decoration: BoxDecoration(
          color: esquema.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
        ),
        child: Column(
          children: [
            Row(children: [
              Icon(Icons.photo_camera_outlined, size: 32, color: esquema.primary),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: Text(
                  'Sin foto. Tómala de lado, con el arete visible.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
                ),
              ),
            ]),
            const SizedBox(height: AgroEspacio.s),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
                onPressed: alCambiar,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Tomar foto'),
              ),
            ),
          ],
        ),
      );
    }
    final marco = ClipRRect(
        borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () => _verCompleta(context),
              child: LayoutBuilder(
                builder: (context, c) => FotoAnimal(
                  api: api,
                  animal: animal,
                  miniatura: false,
                  tamano: c.maxWidth,
                  radio: 0,
                ),
              ),
            ),
            if (alCambiar != null)
              Positioned(
                right: AgroEspacio.s,
                bottom: AgroEspacio.s,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
                  onPressed: alCambiar,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Cambiar foto'),
                ),
              ),
          ],
        ),
      );
    // Con foto: 4:3, sin pasar de 360 px de alto.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: AspectRatio(aspectRatio: 4 / 3, child: marco),
      ),
    );
  }

  void _verCompleta(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(AgroEspacio.m),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            InteractiveViewer(
              child: LayoutBuilder(
                builder: (context, c) => FotoAnimal(
                  api: api,
                  animal: animal,
                  miniatura: false,
                  tamano: c.maxWidth.isFinite ? c.maxWidth : 600,
                  radio: 0,
                ),
              ),
            ),
            Positioned(
              right: AgroEspacio.xs,
              top: AgroEspacio.xs,
              child: IconButton.filledTonal(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pide la foto (cámara o galería), la sube y devuelve la ficha actualizada.
/// Null si se canceló. Los errores se muestran en un SnackBar.
Future<AnimalDetalle?> cambiarFotoAnimal(BuildContext context, {required ApiClient api, required String animalId}) async {
  final origen = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Tomar foto'),
            subtitle: const Text('De lado, con el arete visible'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
          const SizedBox(height: AgroEspacio.s),
        ],
      ),
    ),
  );
  if (origen == null) return null;

  final XFile? archivo;
  try {
    // 1600 px y calidad 82: ~300 KB, suficiente para leer el arete y rápido de subir con mala señal.
    archivo = await ImagePicker().pickImage(source: origen, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
  } catch (_) {
    if (context.mounted) _aviso(context, 'No se pudo abrir la cámara o la galería.');
    return null;
  }
  if (archivo == null) return null;

  final bytes = await archivo.readAsBytes();
  if (!context.mounted) return null;
  final cerrar = _mostrarSubiendo(context);
  try {
    final j = await api.subir('/api/animales/$animalId/foto', 'foto', bytes, archivo.name) as Map<String, dynamic>;
    cerrar();
    return AnimalDetalle.desdeJson(j);
  } on ApiException catch (e) {
    cerrar();
    if (context.mounted) _aviso(context, e.mensaje);
    return null;
  }
}

VoidCallback _mostrarSubiendo(BuildContext context) {
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [
        SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
        SizedBox(width: AgroEspacio.m),
        Text('Subiendo foto…'),
      ]),
    ),
  );
  return () => nav.pop();
}

void _aviso(BuildContext context, String texto) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
