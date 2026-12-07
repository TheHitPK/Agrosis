import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../offline/barra_sincronizacion.dart';
import '../sanidad/guias.dart';
import 'modelos.dart';

/// Traslado de animales a otra finca propia. Todo o nada: si uno no se puede
/// mover (arete repetido en el destino, guía que no lo ampara…), el servidor
/// no mueve ninguno y dice cuál fue. Devuelve true si se registró (o quedó en
/// cola sin señal).
class TrasladoPage extends StatefulWidget {
  const TrasladoPage({
    super.key,
    required this.api,
    required this.establecimientoId,
    required this.animales,
    this.guia,
  });

  final ApiClient api;

  /// Finca de origen.
  final String establecimientoId;
  final List<AnimalRef> animales;

  /// Guía SIGMAV de traslado, si se abre desde ella.
  final Guia? guia;

  @override
  State<TrasladoPage> createState() => _TrasladoPageState();
}

class _TrasladoPageState extends State<TrasladoPage> {
  final String _id = uuidV4();
  final _observacion = TextEditingController();
  late final List<bool> _incluidos = List.filled(widget.animales.length, true);

  List<Establecimiento>? _fincas;
  List<Guia> _guias = const [];
  List<Rodeo>? _rodeos;
  String? _destino;
  String? _rodeo;
  String? _guiaId;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;
  String? _errorCarga;

  @override
  void initState() {
    super.initState();
    _guiaId = widget.guia?.id;
    _cargar();
  }

  @override
  void dispose() {
    _observacion.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final fincas = await widget.api.leer('/api/establecimientos') as List<dynamic>;
      List<Guia> guias = const [];
      if (widget.guia == null) {
        final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/guias') as List<dynamic>;
        guias = [
          for (final g in r)
            if (Guia.desdeJson(g as Map<String, dynamic>) case final x
                when x.estado == EstadoGuia.vigente && x.motivo == MotivoGuia.traslado)
              x,
        ];
      }
      if (!mounted) return;
      setState(() {
        _fincas = [
          for (final f in fincas)
            if (Establecimiento.desdeJson(f as Map<String, dynamic>) case final e when e.id != widget.establecimientoId)
              e,
        ];
        _guias = guias;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorCarga = e.mensaje);
    }
  }

  Future<void> _elegirDestino(String? id) async {
    setState(() {
      _destino = id;
      _rodeo = null;
      _rodeos = null;
    });
    if (id == null) return;
    try {
      final r = await widget.api.leer('/api/establecimientos/$id/rodeos') as List<dynamic>;
      if (mounted && _destino == id) {
        setState(() => _rodeos = [for (final x in r) Rodeo.desdeJson(x as Map<String, dynamic>)]);
      }
    } on ApiException {
      if (mounted && _destino == id) setState(() => _rodeos = const []); // sin rodeo: igual se puede mover
    }
  }

  List<int> get _elegidos => [for (var i = 0; i < widget.animales.length; i++) if (_incluidos[i]) i];

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_destino == null) {
      setState(() => _error = 'Elige la finca de destino');
      return;
    }
    if (_elegidos.isEmpty) {
      setState(() => _error = 'Elige al menos un animal');
      return;
    }
    final destino = _fincas!.firstWhere((f) => f.id == _destino);
    final cuerpo = <String, dynamic>{
      'id': _id,
      'fecha': instanteIso(_fecha),
      'destinoId': _destino,
      'animalIds': [for (final i in _elegidos) widget.animales[i].id],
      'rodeoId': ?_rodeo,
      'guiaId': ?_guiaId,
      if (_observacion.text.trim().isNotEmpty) 'observacion': _observacion.text.trim(),
    };
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/traslados',
        cuerpo,
        descripcion: 'Traslado de ${_elegidos.length} ${_elegidos.length == 1 ? 'animal' : 'animales'} '
            'a ${destino.nombre}',
      );
      if (!mounted) return;
      if (r is EnCola) avisarEnCola(context);
      Navigator.of(context).pop(true);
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
    final g = widget.guia;
    final fincas = _fincas;

    Widget cuerpo;
    if (_errorCarga != null) {
      cuerpo = ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
        PanelEstado(
          icono: Icons.cloud_off_outlined,
          titulo: 'No se pudieron cargar las fincas',
          texto: _errorCarga!,
          accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
        ),
      ]);
    } else if (fincas == null) {
      cuerpo = const Center(child: CircularProgressIndicator());
    } else if (fincas.isEmpty) {
      cuerpo = ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: const [
        PanelEstado(
          icono: Icons.home_work_outlined,
          titulo: 'No hay otra finca a la que mover',
          texto: 'Registra la otra finca (o pide acceso a ella) para poder trasladar animales.',
        ),
      ]);
    } else {
      cuerpo = ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          PanelVidrio(
            padding: const EdgeInsets.all(AgroEspacio.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<String>(
                initialValue: _destino,
                decoration: const InputDecoration(labelText: 'Finca de destino'),
                items: [for (final f in fincas) DropdownMenuItem(value: f.id, child: Text(f.nombre))],
                onChanged: _elegirDestino,
              ),
              if (_destino != null) ...[
                sep,
                if (_rodeos == null)
                  const LinearProgressIndicator()
                else
                  DropdownButtonFormField<String?>(
                    key: ValueKey('rodeos-$_destino'),
                    initialValue: _rodeo,
                    decoration: const InputDecoration(
                      labelText: 'Rodeo en la finca de destino',
                      helperText: 'Los rodeos son de cada finca: sin elegir, llega sin rodeo',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Sin rodeo')),
                      for (final r in _rodeos!) DropdownMenuItem<String?>(value: r.id, child: Text(r.nombre)),
                    ],
                    onChanged: (v) => setState(() => _rodeo = v),
                  ),
              ],
              sep,
              CampoFecha(
                etiqueta: 'Fecha del traslado',
                valor: _fecha,
                primera: g?.emitida,
                ultima: DateTime.now(),
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              sep,
              if (g != null)
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Guía de movilización'),
                  child: Text('${g.numero} · vence ${formatearFecha(g.vence)}'),
                )
              else
                DropdownButtonFormField<String?>(
                  initialValue: _guiaId,
                  decoration: InputDecoration(
                    labelText: 'Guía de movilización (SIGMAV)',
                    helperText: _guias.isEmpty ? 'No hay guías de traslado vigentes en esta finca' : null,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Sin guía')),
                    for (final x in _guias)
                      DropdownMenuItem<String?>(value: x.id, child: Text('${x.numero} · vence ${formatearFecha(x.vence)}')),
                  ],
                  onChanged: (v) => setState(() => _guiaId = v),
                ),
              sep,
              TextFormField(
                controller: _observacion,
                decoration: const InputDecoration(labelText: 'Observación (opcional)'),
                maxLines: 2,
              ),
            ]),
          ),
          const SizedBox(height: AgroEspacio.l),
          Text('Animales', style: t.titleMedium),
          Text('${_elegidos.length} de ${widget.animales.length}',
              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          const SizedBox(height: AgroEspacio.s),
          for (var i = 0; i < widget.animales.length; i++) ...[
            FilaTranslucida(
              child: CheckboxListTile(
                value: _incluidos[i],
                onChanged: (v) => setState(() => _incluidos[i] = v ?? false),
                title: Text(widget.animales[i].titulo),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ),
            const SizedBox(height: AgroEspacio.s),
          ],
          if (_error != null) ...[sep, MensajeError(_error!)],
          const SizedBox(height: AgroEspacio.l),
          BotonPrincipal(
            texto: 'Trasladar ${_elegidos.length} ${_elegidos.length == 1 ? 'animal' : 'animales'}',
            cargando: _enviando,
            alPresionar: _guardar,
          ),
        ],
      );
    }

    return PantallaHierbas(
      titulo: 'Trasladar a otra finca',
      subtitulo: g == null ? null : 'Guía ${g.numero}',
      cuerpo: cuerpo,
    );
  }
}
