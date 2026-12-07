import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../offline/barra_sincronizacion.dart';
import '../sanidad/guias.dart';
import 'modelos.dart';

/// Registro de un evento sobre un animal. Devuelve la ficha recalculada o null.
Future<AnimalDetalle?> mostrarNuevoEvento(
  BuildContext context, {
  required ApiClient api,
  required AnimalDetalle detalle,
  required String establecimientoId,
  TipoEvento? tipoInicial,
}) {
  return showModalBottomSheet<AnimalDetalle>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (_) => _FormularioEvento(
      api: api,
      detalle: detalle,
      establecimientoId: establecimientoId,
      tipoInicial: tipoInicial,
    ),
  );
}

class _FormularioEvento extends StatefulWidget {
  const _FormularioEvento({
    required this.api,
    required this.detalle,
    required this.establecimientoId,
    this.tipoInicial,
  });

  final ApiClient api;
  final AnimalDetalle detalle;
  final String establecimientoId;
  final TipoEvento? tipoInicial;

  @override
  State<_FormularioEvento> createState() => _FormularioEventoState();
}

class _FormularioEventoState extends State<_FormularioEvento> {
  final _form = GlobalKey<FormState>();
  final _peso = TextEditingController();
  final _texto1 = TextEditingController(); // toro / comprador / causa
  final _texto2 = TextEditingController(); // guía SIGMAV
  final _numero = TextEditingController(); // precio / meses de gestación
  final _observacion = TextEditingController();
  final _criaId = TextEditingController();
  final _criaPeso = TextEditingController();

  /// Se genera una vez: si el envío falla y se reintenta, el backend no duplica.
  final String _idEvento = uuidV4();

  late TipoEvento _tipo = widget.tipoInicial ?? TipoEvento.pesada;
  DateTime _fecha = DateTime.now();
  String _tipoServicio = 'MONTA';
  String _resultado = 'PRENADA';
  String? _rodeoDestino;
  bool _conCria = true;
  Sexo _criaSexo = Sexo.h;
  List<Rodeo>? _rodeos;
  Guia? _guia; // venta: la guía SIGMAV que la ampara
  bool _enviando = false;
  String? _error;

  // Revisión veterinaria
  double? _condicion;
  Apetito? _apetito;

  // Servicio: toro del establecimiento (opcional; si no, texto libre)
  List<Animal>? _toros;
  String? _toroId;

  Animal get _animal => widget.detalle.animal;

  List<TipoEvento> get _tipos => TipoEvento.values
      .where((t) => t.usuario && (!t.soloHembras || _animal.sexo == Sexo.h))
      .toList();

  @override
  void initState() {
    super.initState();
    if (_tipo == TipoEvento.servicio) _cargarToros();
  }

  @override
  void dispose() {
    for (final c in [_peso, _texto1, _texto2, _numero, _observacion, _criaId, _criaPeso]) {
      c.dispose();
    }
    super.dispose();
  }

  void _elegirTipo(TipoEvento t) {
    setState(() {
      _tipo = t;
      _error = null;
      _texto1.clear();
      _texto2.clear();
      _numero.clear();
      _guia = null;
    });
    if (t == TipoEvento.cambioRodeo && _rodeos == null) _cargarRodeos();
    if (t == TipoEvento.servicio && _toros == null) _cargarToros();
  }

  Future<void> _cargarToros() async {
    try {
      final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/animales') as List<dynamic>;
      if (!mounted) return;
      setState(() => _toros = [
            for (final x in r)
              if ((x as Map<String, dynamic>)['sexo'] == 'M') Animal.desdeJson(x),
          ]);
    } on ApiException {
      if (mounted) setState(() => _toros = const []);
    }
  }

  Future<void> _cargarRodeos() async {
    try {
      final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/rodeos') as List<dynamic>;
      if (mounted) setState(() => _rodeos = [for (final x in r) Rodeo.desdeJson(x as Map<String, dynamic>)]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  static double? _num(String s) => leerNumero(s);

  String? _validarPeso(String? v, {required bool requerido, double max = 2500}) {
    if (v == null || v.trim().isEmpty) return requerido ? 'Indica el peso' : null;
    final n = _num(v);
    return (n == null || n <= 0 || n > max) ? 'Peso no válido' : null;
  }

  Map<String, dynamic> _datos() {
    String? texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return switch (_tipo) {
      TipoEvento.servicio => {
          'tipoServicio': _tipoServicio,
          'toroId': ?_toroId,
          if (_toroId == null) 'toro': ?texto(_texto1),
        },
      TipoEvento.revision => {
          'condicionCorporal': ?_condicion,
          'apetito': ?_apetito?.codigo,
          'temperatura': ?_num(_numero.text),
          'diagnostico': ?texto(_texto1),
          'veterinario': ?texto(_texto2),
        },
      TipoEvento.diagnosticoPrenez => {
          'resultado': _resultado,
          if (_resultado == 'PRENADA') 'mesesGestacion': ?_num(_numero.text),
        },
      TipoEvento.cambioRodeo => {'rodeoId': _rodeoDestino},
      TipoEvento.venta => {
          'precioUsd': ?_num(_numero.text),
          'comprador': ?texto(_texto1),
          if (_guia != null) 'guiaId': _guia!.id else 'guiaMovilizacion': ?texto(_texto2),
        },
      TipoEvento.muerte => {'causa': ?texto(_texto1)},
      _ => {},
    };
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_tipo == TipoEvento.cambioRodeo && _rodeoDestino == null) {
      setState(() => _error = 'Elige el rodeo de destino');
      return;
    }
    if (_tipo.esBaja && !await _confirmarBaja()) return;

    setState(() => _enviando = true);
    try {
      final peso = _num(_peso.text);
      final r = await widget.api.enviarConCola('/api/animales/${_animal.id}/eventos', animalId: _animal.id,
          descripcion: [
            _tipo.etiqueta,
            _animal.identificacion,
            if (peso != null) '${formatearNumero(peso)} kg',
          ].join(' · '), {
        'id': _idEvento,
        'tipo': _tipo.codigo,
        'fecha': instanteIso(_fecha),
        'pesoKg': ?_num(_peso.text),
        'datos': _datos(),
        if (_observacion.text.trim().isNotEmpty) 'observacion': _observacion.text.trim(),
        if (_tipo == TipoEvento.parto && _conCria)
          'cria': {
            'identificacion': _criaId.text.trim(),
            'sexo': _criaSexo.codigo,
            'pesoKg': ?_num(_criaPeso.text),
          },
      });
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(AnimalDetalle.desdeJson(respuesta as Map<String, dynamic>));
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

  Future<void> _elegirGuia() async {
    final g = await elegirGuiaVenta(context,
        api: widget.api,
        establecimientoId: widget.establecimientoId,
        animal: AnimalRef(_animal.id, _animal.identificacion, _animal.nombre));
    if (g != null && mounted) setState(() => _guia = g);
  }

  Future<bool> _confirmarBaja() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Registrar ${_tipo.etiqueta.toLowerCase()} de ${_animal.identificacion}?'),
        content: const Text('El animal sale del inventario activo. Si fue un error, podrás anular el evento desde el historial.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar')),
        ],
      ),
    );
    return r ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const separador = SizedBox(height: AgroEspacio.m);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar evento', style: t.headlineSmall),
              Text(_animal.titulo, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: AgroEspacio.l),
              Wrap(
                spacing: AgroEspacio.s,
                runSpacing: AgroEspacio.s,
                children: [
                  for (final tipo in _tipos)
                    ChoiceChip(
                      avatar: Icon(tipo.icono, size: 18),
                      label: Text(tipo.etiqueta),
                      selected: _tipo == tipo,
                      showCheckmark: false,
                      onSelected: (_) => _elegirTipo(tipo),
                    ),
                ],
              ),
              const SizedBox(height: AgroEspacio.l),
              CampoFecha(
                etiqueta: 'Fecha',
                valor: _fecha,
                primera: widget.detalle.fechaNacimiento,
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              separador,
              ..._camposDelTipo(),
              TextFormField(
                controller: _observacion,
                decoration: InputDecoration(
                  labelText: _tipo == TipoEvento.observacion ? 'Observación' : 'Observación (opcional)',
                ),
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                validator: (v) =>
                    _tipo == TipoEvento.observacion && (v?.trim().isEmpty ?? true) ? 'Escribe la observación' : null,
              ),
              if (_error != null) ...[separador, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar ${_tipo.etiqueta.toLowerCase()}', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _camposDelTipo() {
    const separador = SizedBox(height: AgroEspacio.m);
    Widget campoPeso({required bool requerido, String etiqueta = 'Peso'}) => TextFormField(
          controller: _peso,
          decoration: InputDecoration(labelText: requerido ? etiqueta : '$etiqueta (opcional)', suffixText: 'kg'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) => _validarPeso(v, requerido: requerido),
        );

    switch (_tipo) {
      case TipoEvento.pesada:
        return [campoPeso(requerido: true), separador];
      case TipoEvento.destete:
        return [campoPeso(requerido: false, etiqueta: 'Peso al destete'), separador];
      case TipoEvento.servicio:
        return [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'MONTA', label: Text('Monta natural')),
              ButtonSegment(value: 'IA', label: Text('Inseminación')),
            ],
            selected: {_tipoServicio},
            onSelectionChanged: (s) => setState(() => _tipoServicio = s.first),
            showSelectedIcon: false,
          ),
          separador,
          // Con un toro de la finca, la cría del próximo parto queda con su padre asignado.
          if (_toros != null && _toros!.isNotEmpty && _tipoServicio == 'MONTA') ...[
            DropdownButtonFormField<String?>(
              initialValue: _toroId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Toro',
                helperText: 'La cría del próximo parto quedará como hija de este toro',
              ),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Otro / no registrado')),
                for (final t in _toros!) DropdownMenuItem<String?>(value: t.id, child: Text(t.titulo)),
              ],
              onChanged: (v) => setState(() => _toroId = v),
            ),
            separador,
          ],
          if (_toroId == null || _tipoServicio == 'IA') ...[
            TextFormField(
              controller: _texto1,
              decoration:
                  InputDecoration(labelText: _tipoServicio == 'IA' ? 'Pajuela / toro (opcional)' : 'Toro (opcional)'),
            ),
            separador,
          ],
        ];
      case TipoEvento.revision:
        return [
          Text('Condición corporal: ${_condicion == null ? 'sin evaluar' : formatearNumero(_condicion!)}',
              style: Theme.of(context).textTheme.titleSmall),
          Slider(
            value: _condicion ?? 3,
            min: 1,
            max: 5,
            divisions: 16,
            label: formatearNumero(_condicion ?? 3, decimales: 2),
            onChanged: (v) => setState(() => _condicion = v),
          ),
          Text('1 = muy flaca · 3 = ideal · 5 = obesa', style: Theme.of(context).textTheme.bodySmall),
          separador,
          Text('¿Está comiendo?', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AgroEspacio.s),
          SegmentedButton<Apetito?>(
            segments: [for (final a in Apetito.values) ButtonSegment(value: a, label: Text(a.etiqueta))],
            selected: {_apetito},
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _apetito = s.isEmpty ? null : s.first),
          ),
          separador,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _numero,
                  decoration: const InputDecoration(labelText: 'Temperatura (opcional)', suffixText: '°C'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = _num(v);
                    return (n == null || n < 34 || n > 44) ? 'Entre 34 y 44' : null;
                  },
                ),
              ),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: TextFormField(
                  controller: _texto2,
                  decoration: const InputDecoration(labelText: 'Veterinario (opcional)'),
                  textCapitalization: TextCapitalization.words,
                ),
              ),
            ],
          ),
          separador,
          TextFormField(
            controller: _texto1,
            decoration: const InputDecoration(labelText: 'Diagnóstico / hallazgos (opcional)'),
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 3,
          ),
          separador,
        ];
      case TipoEvento.diagnosticoPrenez:
        return [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'PRENADA', label: Text('Preñada')),
              ButtonSegment(value: 'VACIA', label: Text('Vacía')),
            ],
            selected: {_resultado},
            onSelectionChanged: (s) => setState(() => _resultado = s.first),
            showSelectedIcon: false,
          ),
          separador,
          if (_resultado == 'PRENADA') ...[
            TextFormField(
              controller: _numero,
              decoration: const InputDecoration(labelText: 'Meses de gestación (opcional)'),
              keyboardType: TextInputType.number,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final n = _num(v);
                return (n == null || n < 1 || n > 10) ? 'Entre 1 y 10' : null;
              },
            ),
            separador,
          ],
        ];
      case TipoEvento.parto:
        return [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Registrar la cría'),
            subtitle: const Text('Se crea como animal nuevo, hijo de esta madre'),
            value: _conCria,
            onChanged: (v) => setState(() => _conCria = v),
          ),
          if (_conCria) ...[
            separador,
            SegmentedButton<Sexo>(
              segments: [
                for (final s in Sexo.values) ButtonSegment(value: s, label: Text(s.etiqueta), icon: Icon(s.icono)),
              ],
              selected: {_criaSexo},
              onSelectionChanged: (s) => setState(() => _criaSexo = s.first),
              showSelectedIcon: false,
            ),
            separador,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _criaId,
                    decoration: const InputDecoration(labelText: 'Identificación de la cría'),
                    textCapitalization: TextCapitalization.characters,
                    validator: (v) => _conCria && (v?.trim().isEmpty ?? true) ? 'Requerida' : null,
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _criaPeso,
                    decoration: const InputDecoration(labelText: 'Peso al nacer', suffixText: 'kg'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) => _validarPeso(v, requerido: false, max: 120),
                  ),
                ),
              ],
            ),
          ],
          separador,
        ];
      case TipoEvento.cambioRodeo:
        final opciones = (_rodeos ?? const <Rodeo>[]).where((r) => r.id != _animal.rodeo?.id).toList();
        return [
          if (_rodeos == null)
            const LinearProgressIndicator()
          else if (opciones.isEmpty)
            const Text('No hay otros rodeos en este establecimiento.')
          else
            DropdownButtonFormField<String>(
              initialValue: _rodeoDestino,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Rodeo de destino',
                helperText: _animal.rodeo == null ? null : 'Actual: ${_animal.rodeo!.nombre}',
              ),
              items: [
                for (final r in opciones)
                  DropdownMenuItem(value: r.id, child: Text('${r.nombre} · ${r.proposito.etiqueta}')),
              ],
              onChanged: (v) => setState(() => _rodeoDestino = v),
            ),
          separador,
        ];
      case TipoEvento.venta:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _numero,
                  decoration: const InputDecoration(labelText: 'Precio (opcional)', prefixText: 'USD '),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
              const SizedBox(width: AgroEspacio.m),
              Expanded(child: campoPeso(requerido: false, etiqueta: 'Peso de venta')),
            ],
          ),
          separador,
          TextFormField(controller: _texto1, decoration: const InputDecoration(labelText: 'Comprador (opcional)')),
          separador,
          CampoGuiaVenta(
            guia: _guia,
            alElegir: _elegirGuia,
            alQuitar: () => setState(() => _guia = null),
          ),
          if (_guia == null) ...[
            const SizedBox(height: AgroEspacio.s),
            TextFormField(
              controller: _texto2,
              decoration: InputDecoration(
                labelText: widget.api.exigirGuiaVenta ? 'O solo el N° de guía' : 'O solo el N° de guía (opcional)',
                helperText: widget.api.exigirGuiaVenta
                    ? 'La cuenta exige la guía SIGMAV en las ventas'
                    : 'La guía SIGMAV es obligatoria para trasladar el animal',
              ),
              validator: (v) => widget.api.exigirGuiaVenta && _guia == null && (v?.trim().isEmpty ?? true)
                  ? 'Elige la guía o escribe su número'
                  : null,
            ),
          ],
          separador,
        ];
      case TipoEvento.muerte:
        return [
          TextFormField(
            controller: _texto1,
            decoration: const InputDecoration(labelText: 'Causa', hintText: 'Ej. mordedura de serpiente, timpanismo'),
            validator: (v) => (v?.trim().isEmpty ?? true) ? 'Indica la causa' : null,
          ),
          separador,
        ];
      default:
        return const [];
    }
  }
}
