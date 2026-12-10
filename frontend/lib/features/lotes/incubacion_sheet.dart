import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import 'modelos.dart';

String? _enteroOpcional(String? v, {int minimo = 0}) {
  if (v == null || v.trim().isEmpty) return null;
  final n = leerNumero(v);
  return (n == null || n < minimo || n != n.roundToDouble()) ? 'Número entero' : null;
}

/// Envía un registro del lote y cierra la hoja con la ficha recalculada (null si quedó en cola).
Future<void> _enviar(BuildContext context, ApiClient api, Lote l, Map<String, dynamic> cuerpo, String descripcion,
    void Function(String) alError) async {
  try {
    final r = await api.enviarConCola('/api/lotes/${l.id}/eventos', cuerpo, descripcion: descripcion, animalId: l.id);
    if (!context.mounted) return;
    switch (r) {
      case Enviado(:final respuesta):
        Navigator.of(context).pop(LoteDetalle.desdeJson(respuesta as Map<String, dynamic>));
      case EnCola():
        avisarEnCola(context);
        Navigator.of(context).pop();
    }
  } on ApiException catch (e) {
    alError(e.mensaje);
  }
}

/// Poner huevos a incubar: en la incubadora o bajo gallinas cluecas.
class IncubarSheet extends StatefulWidget {
  const IncubarSheet({super.key, required this.api, required this.lote, required this.apartados});

  final ApiClient api;
  final Lote lote;

  /// Huevos apartados para incubar que todavía no se pusieron.
  final int apartados;

  @override
  State<IncubarSheet> createState() => _IncubarSheetState();
}

class _IncubarSheetState extends State<IncubarSheet> {
  final _form = GlobalKey<FormState>();
  final _huevos = TextEditingController();
  final _cluecas = TextEditingController();
  final String _id = uuidV4();
  late bool _clueca = widget.lote.proposito == PropositoLote.patio;
  late bool _comprados = widget.apartados == 0;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _huevos.dispose();
    _cluecas.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final huevos = leerNumero(_huevos.text)!.round();
    if (!_comprados && huevos > widget.apartados) {
      setState(() => _error = 'Hay ${formatearEntero(widget.apartados)} huevos apartados para incubar');
      return;
    }
    setState(() => _enviando = true);
    await _enviar(
      context,
      widget.api,
      widget.lote,
      {
        'id': _id,
        'tipo': 'INCUBACION',
        'fecha': instanteIso(_fecha),
        'cantidad': huevos,
        'datos': {
          'metodo': _clueca ? 'CLUECA' : 'INCUBADORA',
          if (_comprados) 'comprados': true,
          if (_clueca) 'cluecas': ?leerNumero(_cluecas.text)?.round(),
        },
      },
      'Incubación · ${widget.lote.codigo} · ${formatearEntero(huevos)} huevos',
      (m) => setState(() => _error = m),
    );
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final dias = diasIncubacion(widget.lote.especieId);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Poner a incubar', style: t.headlineSmall),
              Text('${widget.lote.codigo} · nacen a los $dias días',
                  style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: AgroEspacio.l),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Incubadora'), icon: Icon(Icons.thermostat_rounded)),
                  ButtonSegment(value: true, label: Text('Gallina clueca'), icon: Icon(Icons.egg_alt_outlined)),
                ],
                selected: {_clueca},
                onSelectionChanged: (s) => setState(() => _clueca = s.first),
                showSelectedIcon: false,
              ),
              sep,
              CampoFecha(
                etiqueta: 'Fecha',
                valor: _fecha,
                primera: widget.lote.fechaIngreso,
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _huevos,
                    decoration: const InputDecoration(labelText: 'Huevos puestos', suffixText: 'huevos'),
                    keyboardType: TextInputType.number,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Indica cuántos huevos'
                        : _enteroOpcional(v, minimo: 1),
                  ),
                ),
                if (_clueca) ...[
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _cluecas,
                      decoration: const InputDecoration(labelText: 'Cluecas (opcional)'),
                      keyboardType: TextInputType.number,
                      validator: (v) => _enteroOpcional(v, minimo: 1),
                    ),
                  ),
                ],
              ]),
              sep,
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Huevos fértiles comprados'),
                subtitle: Text(_comprados
                    ? 'No salen de los apartados del lote'
                    : 'Salen de los apartados: ${formatearEntero(widget.apartados)} disponibles'),
                value: _comprados,
                onChanged: (v) => setState(() => _comprados = v),
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Destino { mismo, nuevo, otro, venta }

/// Nacimiento de una incubación: los nacidos van a un lote (el mismo, uno nuevo u otro abierto) o se venden.
class NacimientoSheet extends StatefulWidget {
  const NacimientoSheet({super.key, required this.api, required this.lote, required this.incubacion});

  final ApiClient api;
  final Lote lote;
  final Incubacion incubacion;

  @override
  State<NacimientoSheet> createState() => _NacimientoSheetState();
}

class _NacimientoSheetState extends State<NacimientoSheet> {
  final _form = GlobalKey<FormState>();
  final _nacidos = TextEditingController();
  final _infertiles = TextEditingController();
  final _codigo = TextEditingController();
  final _galpon = TextEditingController();
  final _pesoG = TextEditingController();
  final _precio = TextEditingController();
  final _comprador = TextEditingController();
  final String _id = uuidV4();

  // Las criollas de patio crían con la clueca: por defecto se quedan en el mismo lote.
  late _Destino _destino =
      widget.lote.proposito == PropositoLote.patio && widget.lote.activo ? _Destino.mismo : _Destino.nuevo;
  late PropositoLote _proposito = PropositoLote.levante;
  List<Lote>? _otros;
  String? _otroId;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  Lote get _l => widget.lote;

  @override
  void dispose() {
    for (final c in [_nacidos, _infertiles, _codigo, _galpon, _pesoG, _precio, _comprador]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarOtros() async {
    try {
      final r = await widget.api.leer('/api/establecimientos/${_l.establecimientoId}/lotes') as List<dynamic>;
      if (!mounted) return;
      setState(() => _otros = [
            for (final j in r.cast<Map<String, dynamic>>())
              if ((j['especieId'] as num).toInt() == _l.especieId && j['id'] != _l.id && j['estado'] == 'ACTIVO')
                Lote.desdeJson(j),
          ]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  void _elegirDestino(_Destino d) {
    setState(() => _destino = d);
    if (d == _Destino.otro && _otros == null) _cargarOtros();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final nacidos = leerNumero(_nacidos.text)?.round() ?? 0;
    if (nacidos > widget.incubacion.huevos) {
      setState(() => _error = 'Se pusieron ${formatearEntero(widget.incubacion.huevos)} huevos');
      return;
    }
    if (nacidos > 0 && _destino == _Destino.otro && _otroId == null) {
      setState(() => _error = 'Elige el lote');
      return;
    }
    final peso = leerNumero(_pesoG.text);
    final datos = <String, dynamic>{
      'incubacionId': widget.incubacion.id,
      'infertiles': ?leerNumero(_infertiles.text)?.round(),
      if (nacidos > 0) ...switch (_destino) {
        _Destino.mismo => {'loteId': _l.id},
        _Destino.otro => {'loteId': _otroId},
        _Destino.nuevo || _Destino.venta => {
            if (_codigo.text.trim().isNotEmpty) 'codigoLote': _codigo.text.trim(),
            'proposito': _proposito.codigo,
            if (_galpon.text.trim().isNotEmpty) 'ubicacion': _galpon.text.trim(),
            if (_destino == _Destino.venta) 'precioUsd': ?leerNumero(_precio.text),
            if (_destino == _Destino.venta && _comprador.text.trim().isNotEmpty) 'comprador': _comprador.text.trim(),
          },
      },
      if (nacidos > 0 && peso != null) 'pesoPromedioKg': peso / 1000,
    };
    setState(() => _enviando = true);
    await _enviar(
      context,
      widget.api,
      _l,
      {
        'id': _id,
        'tipo': 'ECLOSION',
        'fecha': instanteIso(_fecha),
        if (nacidos > 0) 'cantidad': nacidos,
        'datos': datos,
      },
      'Nacimiento · ${_l.codigo} · ${formatearEntero(nacidos)} nacidos',
      (m) => setState(() => _error = m),
    );
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final inc = widget.incubacion;
    final nuevo = _destino == _Destino.nuevo || _destino == _Destino.venta;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar nacimiento', style: t.headlineSmall),
              Text(
                '${formatearEntero(inc.huevos)} huevos puestos el ${formatearFecha(inc.fecha)}'
                '${inc.clueca ? ' bajo clueca' : ' en incubadora'}',
                style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AgroEspacio.l),
              CampoFecha(
                etiqueta: 'Fecha del nacimiento',
                valor: _fecha,
                primera: inc.fecha,
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _nacidos,
                    decoration: const InputDecoration(labelText: 'Nacidos vivos', suffixText: 'pollitos'),
                    keyboardType: TextInputType.number,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Indica cuántos nacieron (0 si ninguno)' : _enteroOpcional(v),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _infertiles,
                    decoration: const InputDecoration(labelText: 'Infértiles (opcional)', helperText: 'Claros al ovoscopio'),
                    keyboardType: TextInputType.number,
                    validator: _enteroOpcional,
                  ),
                ),
              ]),
              if ((leerNumero(_nacidos.text) ?? 0) > 0) ...[
                sep,
                Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                  if (_l.activo)
                    ChoiceChip(
                      label: const Text('Se quedan en este lote'),
                      selected: _destino == _Destino.mismo,
                      showCheckmark: false,
                      onSelected: (_) => _elegirDestino(_Destino.mismo),
                    ),
                  ChoiceChip(
                    label: const Text('Lote nuevo'),
                    selected: _destino == _Destino.nuevo,
                    showCheckmark: false,
                    onSelected: (_) => _elegirDestino(_Destino.nuevo),
                  ),
                  ChoiceChip(
                    label: const Text('A otro lote'),
                    selected: _destino == _Destino.otro,
                    showCheckmark: false,
                    onSelected: (_) => _elegirDestino(_Destino.otro),
                  ),
                  ChoiceChip(
                    label: const Text('Se venden'),
                    selected: _destino == _Destino.venta,
                    showCheckmark: false,
                    onSelected: (_) => _elegirDestino(_Destino.venta),
                  ),
                ]),
                sep,
                if (_destino == _Destino.otro)
                  if (_otros == null)
                    const LinearProgressIndicator()
                  else if (_otros!.isEmpty)
                    const Text('No hay otro lote abierto de esta especie en la finca')
                  else
                    DropdownButtonFormField<String>(
                      initialValue: _otroId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Lote'),
                      items: [
                        for (final o in _otros!)
                          DropdownMenuItem(
                              value: o.id, child: Text('${o.codigo} · ${o.proposito.etiqueta} · ${o.cantidadActual}')),
                      ],
                      onChanged: (v) => setState(() => _otroId = v),
                    ),
                if (nuevo) ...[
                  if (_destino == _Destino.nuevo) ...[
                    Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                      for (final p in PropositoLote.para(_l.especieId))
                        ChoiceChip(
                          label: Text(p.etiqueta),
                          selected: _proposito == p,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _proposito = p),
                        ),
                    ]),
                    sep,
                  ],
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: TextFormField(
                        controller: _codigo,
                        decoration: InputDecoration(labelText: 'Código (opcional)', hintText: '${_l.codigo}-N…'),
                        textCapitalization: TextCapitalization.characters,
                      ),
                    ),
                    const SizedBox(width: AgroEspacio.m),
                    if (_destino == _Destino.nuevo)
                      Expanded(
                        child: TextFormField(
                          controller: _galpon,
                          decoration: const InputDecoration(labelText: 'Galpón o criadora (opcional)'),
                        ),
                      )
                    else
                      Expanded(
                        child: TextFormField(
                          controller: _precio,
                          decoration: const InputDecoration(labelText: 'Precio total', prefixText: 'USD '),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) {
                            final n = leerNumero(v ?? '');
                            return n == null || n < 0 ? 'Indica el precio' : null;
                          },
                        ),
                      ),
                  ]),
                  if (_destino == _Destino.venta) ...[
                    sep,
                    TextFormField(
                      controller: _comprador,
                      decoration: const InputDecoration(labelText: 'Comprador (opcional)'),
                    ),
                  ],
                ],
                if (_destino != _Destino.venta) ...[
                  sep,
                  TextFormField(
                    controller: _pesoG,
                    decoration: const InputDecoration(labelText: 'Peso promedio (opcional)', suffixText: 'g'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return n == null || n <= 0 || n > 5000 ? 'Peso por pollito en gramos' : null;
                    },
                  ),
                ],
              ],
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}
