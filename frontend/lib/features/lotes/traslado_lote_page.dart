import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import '../sanidad/guias.dart';
import 'modelos.dart';

/// Traslado de un lote entero a otra finca propia. Es un registro más del
/// lote (idempotente por id, sale sin señal). Devuelve true si se registró
/// (o quedó en cola).
class TrasladoLotePage extends StatefulWidget {
  const TrasladoLotePage({super.key, required this.api, required this.lote});

  final ApiClient api;
  final Lote lote;

  @override
  State<TrasladoLotePage> createState() => _TrasladoLotePageState();
}

class _TrasladoLotePageState extends State<TrasladoLotePage> {
  final String _id = uuidV4();
  final _ubicacion = TextEditingController();
  final _observacion = TextEditingController();

  List<Establecimiento>? _fincas;
  List<Guia> _guias = const [];
  String? _destino;
  String? _guiaId;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;
  String? _errorCarga;

  Lote get _l => widget.lote;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _ubicacion.dispose();
    _observacion.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final r = await Future.wait([
        widget.api.leer('/api/establecimientos'),
        widget.api.leer('/api/establecimientos/${_l.establecimientoId}/guias?loteId=${_l.id}'),
      ]);
      if (!mounted) return;
      setState(() {
        _fincas = [
          for (final f in r[0] as List<dynamic>)
            if (Establecimiento.desdeJson(f as Map<String, dynamic>) case final e when e.id != _l.establecimientoId) e,
        ];
        _guias = [
          for (final g in r[1] as List<dynamic>)
            if (Guia.desdeJson(g as Map<String, dynamic>) case final x
                when x.estado == EstadoGuia.vigente && x.motivo == MotivoGuia.traslado)
              x,
        ];
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorCarga = e.mensaje);
    }
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_destino == null) {
      setState(() => _error = 'Elige la finca de destino');
      return;
    }
    final destino = _fincas!.firstWhere((f) => f.id == _destino);
    final ubicacion = _ubicacion.text.trim();
    final observacion = _observacion.text.trim();
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola(
        '/api/lotes/${_l.id}/eventos',
        {
          'id': _id,
          'tipo': 'TRASLADO',
          'fecha': instanteIso(_fecha),
          'datos': {
            'destinoId': _destino,
            if (ubicacion.isNotEmpty) 'ubicacion': ubicacion,
            'guiaId': ?_guiaId,
          },
          if (observacion.isNotEmpty) 'observacion': observacion,
        },
        descripcion: 'Traslado · ${_l.codigo} a ${destino.nombre}',
        animalId: _l.id,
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
          texto: 'Registra la otra finca (o pide acceso a ella) para poder trasladar el lote.',
        ),
      ]);
    } else {
      cuerpo = ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          Text('Se mueve el lote entero: ${formatearEntero(_l.cantidadActual)} ${_l.animales}.',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
          sep,
          PanelVidrio(
            padding: const EdgeInsets.all(AgroEspacio.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<String>(
                initialValue: _destino,
                decoration: const InputDecoration(labelText: 'Finca de destino'),
                items: [for (final f in fincas) DropdownMenuItem(value: f.id, child: Text(f.nombre))],
                onChanged: (v) => setState(() => _destino = v),
              ),
              sep,
              TextFormField(
                controller: _ubicacion,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Ubicación en la finca de destino (opcional)',
                  hintText: 'Galpón 3, corral 2…',
                ),
              ),
              CampoFecha(
                etiqueta: 'Fecha del traslado',
                valor: _fecha,
                primera: _l.fechaIngreso,
                ultima: DateTime.now(),
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              sep,
              DropdownButtonFormField<String?>(
                initialValue: _guiaId,
                decoration: InputDecoration(
                  labelText: 'Guía de movilización (SIGMAV)',
                  helperText: _guias.isEmpty ? 'No hay guías de traslado vigentes para este lote' : null,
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
          if (_error != null) ...[sep, MensajeError(_error!)],
          const SizedBox(height: AgroEspacio.l),
          BotonPrincipal(texto: 'Trasladar el lote', cargando: _enviando, alPresionar: _guardar),
        ],
      );
    }

    return PantallaHierbas(titulo: 'Trasladar ${_l.codigo}', subtitulo: 'A otra finca propia', cuerpo: cuerpo);
  }
}
