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

/// Partir un lote: parte de los animales pasa a un lote nuevo, en esta finca
/// o en otra propia (así se traslada solo una parte). El id del lote nuevo lo
/// genera la app: sale sin señal y reenviar no duplica. Devuelve el texto para
/// avisar (o null si no se hizo nada).
class DivisionLotePage extends StatefulWidget {
  const DivisionLotePage({super.key, required this.api, required this.lote});

  final ApiClient api;
  final Lote lote;

  @override
  State<DivisionLotePage> createState() => _DivisionLotePageState();
}

class _DivisionLotePageState extends State<DivisionLotePage> {
  final String _id = uuidV4();
  final _form = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _cantidad = TextEditingController();
  final _ubicacion = TextEditingController();
  final _observacion = TextEditingController();

  List<Establecimiento>? _otrasFincas;
  List<Guia> _guias = const [];
  String? _destino; // null = esta finca
  String? _guiaId;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;
  String? _errorCarga;

  Lote get _l => widget.lote;

  @override
  void initState() {
    super.initState();
    _codigo.text = '${_l.codigo}-B';
    _cargar();
  }

  @override
  void dispose() {
    _codigo.dispose();
    _cantidad.dispose();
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
        _otrasFincas = [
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

  String? _validarCantidad(String? v) {
    final n = leerNumero(v ?? '');
    if (n == null || n <= 0 || n != n.roundToDouble()) return 'Escribe cuántos animales pasan';
    if (n >= _l.cantidadActual) {
      return 'Tienen que quedar animales (hay ${formatearEntero(_l.cantidadActual)})'
          '${_destino != null ? '; para llevar el lote entero usa el traslado' : ''}';
    }
    return null;
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final cantidad = leerNumero(_cantidad.text)!.toInt();
    final codigo = _codigo.text.trim().toUpperCase();
    final ubicacion = _ubicacion.text.trim();
    final observacion = _observacion.text.trim();
    final destino = _destino == null ? null : _otrasFincas!.firstWhere((f) => f.id == _destino);
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola(
        '/api/lotes/${_l.id}/division',
        {
          'id': _id,
          'codigo': codigo,
          'cantidad': cantidad,
          'fecha': instanteIso(_fecha),
          'destinoId': ?_destino,
          if (ubicacion.isNotEmpty) 'ubicacion': ubicacion,
          if (_destino != null) 'guiaId': ?_guiaId,
          if (observacion.isNotEmpty) 'observacion': observacion,
        },
        descripcion: 'División · ${_l.codigo}: $cantidad al lote $codigo${destino == null ? '' : ' en ${destino.nombre}'}',
        animalId: _l.id,
      );
      if (!mounted) return;
      if (r is EnCola) avisarEnCola(context);
      Navigator.of(context).pop(
          '${formatearEntero(cantidad)} ${nombreAnimales(_l.especieId, cantidad: cantidad)} al lote $codigo'
          '${destino == null ? '' : ' en ${destino.nombre}'}');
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
    final otras = _otrasFincas;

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
    } else if (otras == null) {
      cuerpo = const Center(child: CircularProgressIndicator());
    } else {
      cuerpo = Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
          children: [
            Text(
              'El lote tiene ${formatearEntero(_l.cantidadActual)} ${_l.animales}. Los que separes pasan a un lote '
              'nuevo con la edad, el peso promedio y el retiro sanitario de hoy; los gastos de antes quedan en ${_l.codigo}.',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
            ),
            sep,
            PanelVidrio(
              padding: const EdgeInsets.all(AgroEspacio.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      controller: _cantidad,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Cuántos pasan'),
                      validator: _validarCantidad,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _codigo,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'Código del lote nuevo'),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Escribe el código' : null,
                    ),
                  ),
                ]),
                DropdownButtonFormField<String?>(
                  initialValue: _destino,
                  decoration: const InputDecoration(labelText: 'Finca'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Esta misma finca')),
                    for (final f in otras) DropdownMenuItem<String?>(value: f.id, child: Text(f.nombre)),
                  ],
                  onChanged: (v) => setState(() {
                    _destino = v;
                    if (v == null) _guiaId = null;
                  }),
                ),
                sep,
                TextFormField(
                  controller: _ubicacion,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Ubicación del lote nuevo (opcional)',
                    hintText: 'Galpón 3, corral 2…',
                  ),
                ),
                CampoFecha(
                  etiqueta: 'Fecha',
                  valor: _fecha,
                  primera: _l.fechaIngreso,
                  ultima: DateTime.now(),
                  alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
                ),
                if (_destino != null) ...[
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
                        DropdownMenuItem<String?>(
                            value: x.id, child: Text('${x.numero} · vence ${formatearFecha(x.vence)}')),
                    ],
                    onChanged: (v) => setState(() => _guiaId = v),
                  ),
                ],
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
            BotonPrincipal(texto: 'Partir el lote', cargando: _enviando, alPresionar: _guardar),
          ],
        ),
      );
    }

    return PantallaHierbas(titulo: 'Partir ${_l.codigo}', subtitulo: 'Separar animales en un lote nuevo', cuerpo: cuerpo);
  }
}
