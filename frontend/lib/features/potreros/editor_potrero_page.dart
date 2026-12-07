import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../offline/barra_sincronizacion.dart';
import 'importar.dart';
import 'mapa.dart';
import 'modelos.dart';
import 'potreros_page.dart' show clavePastoreo;
import 'recorrido_gps.dart';
import 'recorrido_gps_page.dart';

/// Alta o edición de un potrero: se dibuja tocando las esquinas de la cerca en
/// orden. Devuelve el panel de la finca actualizado (o null).
class EditorPotreroPage extends StatefulWidget {
  const EditorPotreroPage({
    super.key,
    required this.api,
    required this.establecimientoId,
    required this.panel,
    this.potrero,
    this.fuenteGps,
  });

  /// Posiciones para caminar la cerca (los tests pasan una propia).
  final FuenteGps? fuenteGps;

  final ApiClient api;
  final String establecimientoId;
  final PanelPastoreo panel;

  /// Null = potrero nuevo.
  final Potrero? potrero;

  @override
  State<EditorPotreroPage> createState() => _EditorPotreroPageState();
}

class _EditorPotreroPageState extends State<EditorPotreroPage> {
  final _form = GlobalKey<FormState>();
  final String _id = uuidV4();
  late final _nombre = TextEditingController(text: widget.potrero?.nombre ?? _nombreSugerido());
  late final _pasto = TextEditingController(text: widget.potrero?.pasto ?? '');
  late final _descanso = TextEditingController(text: '${widget.potrero?.descansoObjetivoDias ?? 30}');
  late final _superficie = TextEditingController(
      text: widget.potrero?.tieneMapa == false && widget.potrero?.superficieHa != null
          ? formatearNumero(widget.potrero!.superficieHa!, decimales: 2)
          : '');
  late final List<LatLng> _puntos = [...?widget.potrero?.vertices];
  bool _enviando = false;
  String? _error;

  bool get _editando => widget.potrero != null;

  String _nombreSugerido() => 'Potrero ${widget.panel.potreros.length + 1}';

  @override
  void dispose() {
    for (final c in [_nombre, _pasto, _descanso, _superficie]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Trae el borde de un KML/KMZ/GeoJSON (Google Earth, QGIS, un GPS). Si el
  /// archivo tiene varios, se elige cuál; el nombre se toma si no se escribió otro.
  Future<void> _importar() async {
    final PlatformFile? f;
    try {
      f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['kml', 'kmz', 'geojson', 'json']);
    } catch (_) {
      setState(() => _error = 'No se pudo abrir el archivo');
      return;
    }
    if (f == null || !mounted) return;
    final List<PoligonoImportado> leidos;
    try {
      leidos = leerPoligonos(f.name, await f.readAsBytes());
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    final elegido = leidos.length == 1
        ? leidos.single
        : await showDialog<PoligonoImportado>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('${leidos.length} polígonos en el archivo'),
              children: [
                for (final (i, p) in leidos.indexed)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, p),
                    child: Text('${p.nombre ?? 'Polígono ${i + 1}'} · '
                        '≈ ${formatearNumero(hectareasAproximadas(p.puntos), decimales: 1)} ha'),
                  ),
              ],
            ),
          );
    if (elegido == null || !mounted) return;
    setState(() {
      _error = null;
      _puntos
        ..clear()
        ..addAll(elegido.puntos);
      if (elegido.nombre != null && (_nombre.text.trim().isEmpty || _nombre.text == _nombreSugerido())) {
        _nombre.text = elegido.nombre!;
      }
    });
  }

  /// Marca el borde recorriendo la cerca con el GPS del teléfono.
  Future<void> _caminar() async {
    if (_puntos.isNotEmpty) {
      final reemplazar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Reemplazar el dibujo?'),
          content: const Text('El recorrido con el GPS reemplaza las esquinas marcadas.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Caminar')),
          ],
        ),
      );
      if (reemplazar != true || !mounted) return;
    }
    final borde = await Navigator.of(context).push<List<LatLng>>(MaterialPageRoute(
      builder: (_) => RecorridoGpsPage(
        panel: widget.panel,
        potreroId: widget.potrero?.id,
        fuente: widget.fuenteGps ?? gpsDelTelefono,
      ),
    ));
    if (borde == null || !mounted) return;
    setState(() {
      _error = null;
      _puntos
        ..clear()
        ..addAll(borde);
    });
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_puntos.isNotEmpty && _puntos.length < 3) {
      setState(() => _error = 'Marca al menos 3 esquinas, o borra el dibujo y escribe la superficie');
      return;
    }
    setState(() => _enviando = true);
    final cuerpo = <String, dynamic>{
      'nombre': _nombre.text.trim(),
      if (_puntos.length >= 3) 'vertices': [for (final p in _puntos) [p.latitude, p.longitude]],
      if (_puntos.isEmpty) 'superficieHa': ?leerNumero(_superficie.text),
      'pasto': _pasto.text.trim(),
      'descansoObjetivoDias': leerNumero(_descanso.text)!.round(),
    };
    try {
      if (_editando) {
        final r = await widget.api.put('/api/potreros/${widget.potrero!.id}', cuerpo);
        if (mounted) Navigator.of(context).pop(PanelPastoreo.desdeJson(r as Map<String, dynamic>));
        return;
      }
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/potreros',
        {'id': _id, ...cuerpo},
        descripcion: 'Nuevo potrero · ${_nombre.text.trim()}',
        animalId: clavePastoreo(widget.establecimientoId),
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(PanelPastoreo.desdeJson(respuesta as Map<String, dynamic>));
        case EnCola():
          avisarEnCola(context);
          Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final otros = widget.panel.potreros.where((p) => p.id != widget.potrero?.id).toList();
    final ha = hectareasAproximadas(_puntos);
    final encuadre = _puntos.length >= 2 ? _puntos : null;

    return PantallaHierbas(
      titulo: _editando ? 'Editar potrero' : 'Nuevo potrero',
      cuerpo: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          Text('Toca las esquinas de la cerca en orden, dando la vuelta al potrero, '
              'camínala con el GPS del teléfono o importa el borde desde Google Earth (KML/KMZ) o un GeoJSON.',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
          const SizedBox(height: AgroEspacio.s),
          MarcoMapa(
            alto: 380,
            child: MapaPotreros(
              potreros: otros,
              fuentes: widget.panel.fuentes,
              centro: widget.panel.centro,
              encuadre: encuadre,
              alTocar: (p) => setState(() => _puntos.add(p)),
              capasExtra: [
                if (_puntos.length >= 3)
                  PolygonLayer(polygons: [
                    Polygon(
                      points: _puntos,
                      color: esquema.primary.withValues(alpha: 0.25),
                      borderColor: esquema.primary,
                      borderStrokeWidth: 3,
                    ),
                  ])
                else if (_puntos.length == 2)
                  PolylineLayer(polylines: [Polyline(points: _puntos, color: esquema.primary, strokeWidth: 3)]),
                MarkerLayer(markers: [
                  for (var i = 0; i < _puntos.length; i++)
                    Marker(
                      point: _puntos[i],
                      width: 22,
                      height: 22,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: esquema.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: esquema.surface, width: 2),
                        ),
                        child: Text('${i + 1}',
                            style: t.labelSmall?.copyWith(color: esquema.onPrimary, fontSize: 10)),
                      ),
                    ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: AgroEspacio.s),
          Row(
            children: [
              Expanded(
                child: Text(
                  _puntos.isEmpty
                      ? 'Sin dibujo'
                      : _puntos.length < 3
                          ? '${_puntos.length} ${_puntos.length == 1 ? 'esquina' : 'esquinas'}: faltan más'
                          : '${_puntos.length} esquinas · ≈ ${formatearNumero(ha, decimales: ha < 10 ? 2 : 1)} ha',
                  style: t.titleSmall,
                ),
              ),
              IconButton(
                tooltip: 'Caminar la cerca con el GPS',
                onPressed: _caminar,
                icon: const Icon(Icons.directions_walk_rounded),
              ),
              IconButton(
                tooltip: 'Importar KML, KMZ o GeoJSON',
                onPressed: _importar,
                icon: const Icon(Icons.file_open_outlined),
              ),
              IconButton(
                tooltip: 'Quitar la última esquina',
                onPressed: _puntos.isEmpty ? null : () => setState(_puntos.removeLast),
                icon: const Icon(Icons.undo_rounded),
              ),
              IconButton(
                tooltip: 'Borrar el dibujo',
                onPressed: _puntos.isEmpty ? null : () => setState(_puntos.clear),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          sep,
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nombre,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                  textCapitalization: TextCapitalization.sentences,
                  validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
                ),
                sep,
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      controller: _pasto,
                      decoration: const InputDecoration(labelText: 'Pasto (opcional)', hintText: 'Ej. Brachiaria'),
                      textCapitalization: TextCapitalization.sentences,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _descanso,
                      decoration: const InputDecoration(labelText: 'Descanso', suffixText: 'días'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final n = leerNumero(v ?? '');
                        return (n == null || n < 1 || n > 365) ? 'Entre 1 y 365' : null;
                      },
                    ),
                  ),
                ]),
                if (_puntos.isEmpty) ...[
                  sep,
                  TextFormField(
                    controller: _superficie,
                    decoration: const InputDecoration(
                      labelText: 'Superficie (si no lo dibujas)',
                      suffixText: 'ha',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return (n == null || n <= 0) ? 'No válida' : null;
                    },
                  ),
                ],
              ],
            ),
          ),
          if (_error != null) ...[sep, MensajeError(_error!)],
          const SizedBox(height: AgroEspacio.l),
          BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
        ],
      ),
    );
  }
}
