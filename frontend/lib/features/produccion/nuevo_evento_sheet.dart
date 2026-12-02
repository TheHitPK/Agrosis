import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'modelos.dart';

/// Registro de un evento sobre un animal. Devuelve la ficha recalculada o null.
Future<AnimalDetalle?> mostrarNuevoEvento(
  BuildContext context, {
  required ApiClient api,
  required AnimalDetalle detalle,
  required String establecimientoId,
}) {
  return showModalBottomSheet<AnimalDetalle>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (_) => _FormularioEvento(api: api, detalle: detalle, establecimientoId: establecimientoId),
  );
}

class _FormularioEvento extends StatefulWidget {
  const _FormularioEvento({required this.api, required this.detalle, required this.establecimientoId});

  final ApiClient api;
  final AnimalDetalle detalle;
  final String establecimientoId;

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

  TipoEvento _tipo = TipoEvento.pesada;
  DateTime _fecha = DateTime.now();
  String _tipoServicio = 'MONTA';
  String _resultado = 'PRENADA';
  String? _rodeoDestino;
  bool _conCria = true;
  Sexo _criaSexo = Sexo.h;
  List<Rodeo>? _rodeos;
  bool _enviando = false;
  String? _error;

  Animal get _animal => widget.detalle.animal;

  List<TipoEvento> get _tipos => TipoEvento.values
      .where((t) => t.usuario && (!t.soloHembras || _animal.sexo == Sexo.h))
      .toList();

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
    });
    if (t == TipoEvento.cambioRodeo && _rodeos == null) _cargarRodeos();
  }

  Future<void> _cargarRodeos() async {
    try {
      final r = await widget.api.get('/api/establecimientos/${widget.establecimientoId}/rodeos') as List<dynamic>;
      if (mounted) setState(() => _rodeos = [for (final x in r) Rodeo.desdeJson(x as Map<String, dynamic>)]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  static double? _num(String s) {
    final t = s.trim();
    return t.isEmpty ? null : double.tryParse(t.replaceAll('.', '').replaceAll(',', '.'));
  }

  String? _validarPeso(String? v, {required bool requerido, double max = 2500}) {
    if (v == null || v.trim().isEmpty) return requerido ? 'Indica el peso' : null;
    final n = _num(v);
    return (n == null || n <= 0 || n > max) ? 'Peso no válido' : null;
  }

  Map<String, dynamic> _datos() {
    String? texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return switch (_tipo) {
      TipoEvento.servicio => {'tipoServicio': _tipoServicio, 'toro': ?texto(_texto1)},
      TipoEvento.diagnosticoPrenez => {
          'resultado': _resultado,
          if (_resultado == 'PRENADA') 'mesesGestacion': ?_num(_numero.text),
        },
      TipoEvento.cambioRodeo => {'rodeoId': _rodeoDestino},
      TipoEvento.venta => {
          'precioUsd': ?_num(_numero.text),
          'comprador': ?texto(_texto1),
          'guiaMovilizacion': ?texto(_texto2),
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
      final r = await widget.api.post('/api/animales/${_animal.id}/eventos', {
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
      if (mounted) Navigator.of(context).pop(AnimalDetalle.desdeJson(r as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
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
          TextFormField(
            controller: _texto1,
            decoration: InputDecoration(labelText: _tipoServicio == 'IA' ? 'Pajuela / toro (opcional)' : 'Toro (opcional)'),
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
          TextFormField(
            controller: _texto2,
            decoration: const InputDecoration(
              labelText: 'N° de guía de movilización SIGMAV',
              helperText: 'Documento INSAI obligatorio para trasladar el animal',
            ),
          ),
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
