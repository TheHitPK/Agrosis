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

  // Cerdas: parto con camada y destete de la camada.
  final _vivos = TextEditingController();
  final _muertos = TextEditingController();
  final _momificados = TextEditingController();
  final _pesoCamada = TextEditingController();
  final _destetados = TextEditingController();
  final _pesoDestete = TextEditingController();
  final _codigoLote = TextEditingController();
  final _ubicacion = TextEditingController();
  String _destinoCamada = 'NUEVO'; // NUEVO, EXISTENTE o VENTA
  String _propositoLote = 'LEVANTE';
  List<Map<String, dynamic>>? _lotesAbiertos;
  String? _loteId;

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

  /// Cerdo (especie 2): la camada se cuenta en el parto y se desteta a un lote.
  bool get _cerdo => _animal.especieId == 2;

  List<TipoEvento> get _tipos => TipoEvento.values
      .where((t) => t.usuario && (!t.soloHembras || _animal.sexo == Sexo.h))
      .where((t) => t != TipoEvento.desteteCamada || _cerdo)
      .toList();

  @override
  void initState() {
    super.initState();
    if (_cerdo) _conCria = false; // los lechones no se registran uno por uno
    if (_tipo == TipoEvento.servicio) _cargarToros();
    if (_tipo == TipoEvento.desteteCamada) _cargarLotes();
  }

  @override
  void dispose() {
    for (final c in [
      _peso, _texto1, _texto2, _numero, _observacion, _criaId, _criaPeso, _vivos, _muertos, _momificados,
      _pesoCamada, _destetados, _pesoDestete, _codigoLote, _ubicacion,
    ]) {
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
    if (t == TipoEvento.desteteCamada && _lotesAbiertos == null) _cargarLotes();
  }

  /// Lotes abiertos de cerdos de la finca, para sumarles la camada.
  Future<void> _cargarLotes() async {
    try {
      final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/lotes') as List<dynamic>;
      if (!mounted) return;
      setState(() => _lotesAbiertos = [
            for (final x in r)
              if ((x as Map<String, dynamic>)['especieId'] == _animal.especieId) x,
          ]);
    } on ApiException {
      if (mounted) setState(() => _lotesAbiertos = const []);
    }
  }

  Future<void> _cargarToros() async {
    try {
      final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/animales') as List<dynamic>;
      if (!mounted) return;
      setState(() => _toros = [
            for (final x in r)
              if ((x as Map<String, dynamic>)['sexo'] == 'M' && x['especieId'] == _animal.especieId)
                Animal.desdeJson(x),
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
      TipoEvento.parto when _cerdo => {
          'nacidosVivos': ?_num(_vivos.text)?.round(),
          'nacidosMuertos': ?_num(_muertos.text)?.round(),
          'momificados': ?_num(_momificados.text)?.round(),
          'pesoCamadaKg': ?_num(_pesoCamada.text),
        },
      TipoEvento.desteteCamada => {
          'destetados': _num(_destetados.text)?.round() ?? 0,
          'pesoPromedioKg': ?_num(_pesoDestete.text),
          if (_destinoCamada == 'EXISTENTE') 'loteId': _loteId,
          if (_destinoCamada == 'NUEVO') ...{
            'codigoLote': ?texto(_codigoLote),
            'proposito': _propositoLote,
            'ubicacion': ?texto(_ubicacion),
          },
          if (_destinoCamada == 'VENTA') ...{
            'precioUsd': _num(_numero.text),
            'comprador': ?texto(_texto1),
            'guiaMovilizacion': ?texto(_texto2),
          },
        },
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
    if (_tipo == TipoEvento.desteteCamada && _destinoCamada == 'EXISTENTE' && _loteId == null
        && (_num(_destetados.text) ?? 0) > 0) {
      setState(() => _error = 'Elige el lote al que van los lechones');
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
        if (_tipo == TipoEvento.parto && _conCria && !_cerdo)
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

  Widget _campoEntero(TextEditingController c, String etiqueta, {bool requerido = false, int max = 30}) =>
      TextFormField(
        controller: c,
        decoration: InputDecoration(labelText: etiqueta),
        keyboardType: TextInputType.number,
        validator: (v) {
          if (v == null || v.trim().isEmpty) return requerido ? 'Requerido' : null;
          final n = _num(v);
          return n == null || n < 0 || n > max || n != n.roundToDouble() ? 'De 0 a $max' : null;
        },
      );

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
              decoration: InputDecoration(
                labelText: _cerdo ? 'Verraco' : 'Toro',
                helperText: _cerdo
                    ? 'Queda anotado en la cerda y en la ficha del verraco'
                    : 'La cría del próximo parto quedará como hija de este toro',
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
                  InputDecoration(labelText: _tipoServicio == 'IA'
                      ? (_cerdo ? 'Dosis / verraco (opcional)' : 'Pajuela / toro (opcional)')
                      : (_cerdo ? 'Verraco (opcional)' : 'Toro (opcional)')),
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
      case TipoEvento.parto when _cerdo:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _campoEntero(_vivos, 'Nacidos vivos', requerido: true)),
              const SizedBox(width: AgroEspacio.m),
              Expanded(child: _campoEntero(_muertos, 'Muertos')),
              const SizedBox(width: AgroEspacio.m),
              Expanded(child: _campoEntero(_momificados, 'Momificados')),
            ],
          ),
          separador,
          TextFormField(
            controller: _pesoCamada,
            decoration: const InputDecoration(
              labelText: 'Peso de la camada al nacer (opcional)',
              suffixText: 'kg',
              helperText: 'Todos los vivos juntos',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => _validarPeso(v, requerido: false, max: 60),
          ),
          separador,
        ];
      case TipoEvento.desteteCamada:
        final rep = widget.detalle.reproduccion;
        return [
          if (rep?.camadaAlPie != null) ...[
            Text('Camada al pie: ${rep!.camadaAlPie} lechones · ${rep.diasLactancia ?? 0} días de nacidos',
                style: Theme.of(context).textTheme.bodyMedium),
            separador,
          ] else if (rep != null && rep.diasLactancia == null) ...[
            const MensajeError('La cerda no tiene un parto sin destetar'),
            separador,
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _campoEntero(_destetados, 'Lechones destetados', requerido: true, max: 40)),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: TextFormField(
                  controller: _pesoDestete,
                  decoration: const InputDecoration(labelText: 'Peso promedio (opcional)', suffixText: 'kg'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) => _validarPeso(v, requerido: false, max: 40),
                ),
              ),
            ],
          ),
          separador,
          Text('¿Qué pasa con los lechones?', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AgroEspacio.s),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'NUEVO', label: Text('Lote nuevo')),
              ButtonSegment(value: 'EXISTENTE', label: Text('A un lote')),
              ButtonSegment(value: 'VENTA', label: Text('Se venden')),
            ],
            selected: {_destinoCamada},
            onSelectionChanged: (s) => setState(() => _destinoCamada = s.first),
            showSelectedIcon: false,
          ),
          separador,
          if (_destinoCamada == 'NUEVO') ...[
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'LEVANTE', label: Text('Levante')),
                ButtonSegment(value: 'ENGORDE', label: Text('Engorde')),
              ],
              selected: {_propositoLote},
              onSelectionChanged: (s) => setState(() => _propositoLote = s.first),
              showSelectedIcon: false,
            ),
            separador,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _codigoLote,
                    decoration: const InputDecoration(
                      labelText: 'Código del lote (opcional)',
                      helperText: 'Si lo dejas vacío: cerda-fecha',
                    ),
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 40,
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _ubicacion,
                    decoration: const InputDecoration(labelText: 'Corral (opcional)'),
                    maxLength: 80,
                  ),
                ),
              ],
            ),
          ],
          if (_destinoCamada == 'EXISTENTE') ...[
            if (_lotesAbiertos == null)
              const LinearProgressIndicator()
            else if (_lotesAbiertos!.isEmpty)
              const Text('No hay lotes de cerdos abiertos en esta finca: crea uno nuevo.')
            else
              DropdownButtonFormField<String>(
                initialValue: _loteId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Lote',
                  helperText: 'Los lechones se suman a ese lote (camadas de varias cerdas juntas)',
                ),
                items: [
                  for (final l in _lotesAbiertos!)
                    DropdownMenuItem(
                      value: l['id'] as String,
                      child: Text('${l['codigo']} · ${l['cantidadActual']} cerdos'
                          '${l['ubicacion'] == null ? '' : ' · ${l['ubicacion']}'}'),
                    ),
                ],
                onChanged: (v) => setState(() => _loteId = v),
              ),
            separador,
          ],
          if (_destinoCamada == 'VENTA') ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _numero,
                    decoration: const InputDecoration(
                      labelText: 'Precio total',
                      prefixText: 'USD ',
                      helperText: 'Sale en Finanzas → Ventas',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      final n = _num(v ?? '');
                      return n == null || n < 0 ? 'Indica el precio' : null;
                    },
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _texto1,
                    decoration: const InputDecoration(labelText: 'Comprador (opcional)'),
                  ),
                ),
              ],
            ),
            separador,
            TextFormField(
              controller: _texto2,
              decoration: InputDecoration(
                labelText: widget.api.exigirGuiaVenta ? 'N° de guía' : 'N° de guía (opcional)',
              ),
              validator: (v) =>
                  widget.api.exigirGuiaVenta && (v?.trim().isEmpty ?? true) ? 'La cuenta exige la guía' : null,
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
