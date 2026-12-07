import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../offline/barra_sincronizacion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../produccion/modelos.dart';
import 'modelos.dart';

/// Resultado de una aplicación (para el mensaje de confirmación).
class ResultadoAplicacion {
  const ResultadoAplicacion(this.aplicados, this.repetidos, this.omitidos, this.retiroCarneHasta);
  final int aplicados;
  final int repetidos;

  /// Animales del rodeo que aún no habían nacido en la fecha de aplicación.
  final int omitidos;
  final DateTime? retiroCarneHasta;
}

/// "Aplicado a 25 animales · retiro de carne hasta 05/01/2027".
String mensajeAplicacion(ResultadoAplicacion r) {
  final partes = <String>[
    r.aplicados == 1 ? 'Aplicado a 1 animal' : 'Aplicado a ${r.aplicados} animales',
    if (r.repetidos > 0) '${r.repetidos} ya estaban registrados',
    if (r.omitidos > 0) '${r.omitidos} omitidos (nacieron después de esa fecha)',
    if (r.retiroCarneHasta != null) 'retiro de carne hasta ${formatearFecha(r.retiroCarneHasta!)}',
  ];
  return partes.join(' · ');
}

/// Vacunación, desparasitación o tratamiento. Con [animal] se aplica solo a ese
/// animal; sin él, se elige un rodeo o todo el establecimiento (masiva).
Future<ResultadoAplicacion?> mostrarAplicacion(
  BuildContext context, {
  required ApiClient api,
  required String establecimientoId,
  Animal? animal,
}) {
  return showModalBottomSheet<ResultadoAplicacion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _FormularioAplicacion(api: api, establecimientoId: establecimientoId, animal: animal),
  );
}

enum _Destino { rodeo, todos }

class _FormularioAplicacion extends StatefulWidget {
  const _FormularioAplicacion({required this.api, required this.establecimientoId, this.animal});

  final ApiClient api;
  final String establecimientoId;
  final Animal? animal;

  @override
  State<_FormularioAplicacion> createState() => _FormularioAplicacionState();
}

class _FormularioAplicacionState extends State<_FormularioAplicacion> {
  final _form = GlobalKey<FormState>();
  final _dosis = TextEditingController();
  final _diagnostico = TextEditingController();
  final _aplicadoPor = TextEditingController();
  final _observacion = TextEditingController();

  /// Se fija una vez: reenviar tras un error de red no duplica las aplicaciones.
  final String _lote = uuidV4();

  List<Producto> _productos = const [];
  List<Rodeo> _rodeos = const [];
  Producto? _producto;
  TipoEvento _tipo = TipoEvento.vacunacion;
  Via? _via;
  DateTime _fecha = DateTime.now();
  DateTime? _proxima;
  _Destino _destino = _Destino.rodeo;
  String? _rodeoId;
  bool _enviando = false;
  String? _error;

  bool get _masiva => widget.animal == null;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = await Future.wait([
        widget.api.leer('/api/sanidad/productos'),
        if (_masiva) widget.api.leer('/api/establecimientos/${widget.establecimientoId}/rodeos'),
      ]);
      if (!mounted) return;
      setState(() {
        _productos = [for (final p in r[0] as List<dynamic>) Producto.desdeJson(p as Map<String, dynamic>)];
        if (_masiva) {
          _rodeos = [for (final x in r[1] as List<dynamic>) Rodeo.desdeJson(x as Map<String, dynamic>)];
          if (_rodeos.isEmpty) _destino = _Destino.todos;
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  @override
  void dispose() {
    for (final c in [_dosis, _diagnostico, _aplicadoPor, _observacion]) {
      c.dispose();
    }
    super.dispose();
  }

  void _elegirProducto(Producto? p) {
    setState(() {
      _producto = p;
      if (p != null) _tipo = p.tipo.eventoSugerido;
    });
  }

  Future<void> _nuevoProducto() async {
    final p = await mostrarNuevoProducto(context, widget.api);
    if (p != null && mounted) {
      setState(() => _productos = [..._productos, p]..sort((a, b) => a.nombre.compareTo(b.nombre)));
      _elegirProducto(p);
    }
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_producto == null) {
      setState(() => _error = 'Elige el producto del botiquín (o créalo con el botón +)');
      return;
    }
    if (_masiva && _destino == _Destino.rodeo && _rodeoId == null) {
      setState(() => _error = 'Elige el rodeo');
      return;
    }
    setState(() => _enviando = true);
    try {
      String? texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final destino = !_masiva
          ? widget.animal!.identificacion
          : _destino == _Destino.rodeo
              ? 'rodeo ${_rodeos.where((x) => x.id == _rodeoId).firstOrNull?.nombre ?? ''}'
              : 'todos los animales';
      final envio = await widget.api.enviarConCola(
          '/api/establecimientos/${widget.establecimientoId}/sanidad/aplicaciones',
          descripcion: '${_tipo.etiqueta} · ${_producto!.nombre} · $destino',
          animalId: _masiva ? null : widget.animal!.id, {
        'loteId': _lote,
        'tipo': _tipo.codigo,
        'productoId': _producto!.id,
        'dosis': ?leerNumero(_dosis.text),
        'via': ?_via?.codigo,
        'fecha': instanteIso(_fecha),
        if (!_masiva) 'animalIds': [widget.animal!.id],
        if (_masiva && _destino == _Destino.rodeo) 'rodeoId': _rodeoId,
        if (_masiva && _destino == _Destino.todos) 'todoElEstablecimiento': true,
        if (_proxima != null) 'proximaDosis': fechaIso(_proxima!),
        if (_tipo == TipoEvento.tratamiento) 'diagnostico': ?texto(_diagnostico),
        'aplicadoPor': ?texto(_aplicadoPor),
        'observacion': ?texto(_observacion),
      });
      if (!mounted) return;
      if (envio is EnCola) {
        avisarEnCola(context);
        Navigator.of(context).pop();
        return;
      }
      final r = (envio as Enviado).respuesta as Map<String, dynamic>;
      Navigator.of(context).pop(ResultadoAplicacion(
        r['aplicados'] as int,
        r['repetidos'] as int,
        r['omitidos'] as int,
        r['retiroCarneHasta'] == null ? null : DateTime.parse(r['retiroCarneHasta'] as String),
      ));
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
    final p = _producto;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_masiva ? 'Aplicación masiva' : 'Aplicar medicamento', style: t.headlineSmall),
              if (!_masiva)
                Text(widget.animal!.titulo, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
              const SizedBox(height: AgroEspacio.l),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<Producto>(
                      initialValue: p,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Producto del botiquín',
                        helperText: _productos.isEmpty ? 'Aún no hay productos: créalo con el botón +' : null,
                      ),
                      items: [
                        for (final x in _productos)
                          DropdownMenuItem(
                            value: x,
                            child: Text('${x.nombre} · ${x.tipo.etiqueta}', overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _elegirProducto,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.s),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: IconButton.filledTonal(
                      tooltip: 'Nuevo producto',
                      onPressed: _nuevoProducto,
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ],
              ),
              if (p != null) ...[
                const SizedBox(height: AgroEspacio.s),
                Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.xs, children: [
                  Etiqueta('Retiro: ${p.retiroTexto}', icono: Icons.timer_outlined,
                      color: p.retiroCarneDias > 0 ? esquema.error : null),
                  if (p.costoUnidadUsd != null)
                    Etiqueta('USD ${formatearMonto(p.costoUnidadUsd!)} / ${p.unidad}', icono: Icons.payments_outlined),
                ]),
              ],
              sep,
              SegmentedButton<TipoEvento>(
                segments: const [
                  ButtonSegment(value: TipoEvento.vacunacion, label: Text('Vacuna')),
                  ButtonSegment(value: TipoEvento.desparasitacion, label: Text('Desparasitación')),
                  ButtonSegment(value: TipoEvento.tratamiento, label: Text('Tratamiento')),
                ],
                selected: {_tipo},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _tipo = s.first),
              ),
              sep,
              if (_masiva) ...[
                Text('¿A quiénes?', style: t.titleSmall),
                const SizedBox(height: AgroEspacio.s),
                SegmentedButton<_Destino>(
                  segments: [
                    if (_rodeos.isNotEmpty) const ButtonSegment(value: _Destino.rodeo, label: Text('Un rodeo')),
                    const ButtonSegment(value: _Destino.todos, label: Text('Todos los animales activos')),
                  ],
                  selected: {_destino},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _destino = s.first),
                ),
                if (_destino == _Destino.rodeo && _rodeos.isNotEmpty) ...[
                  const SizedBox(height: AgroEspacio.s),
                  DropdownButtonFormField<String>(
                    initialValue: _rodeoId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Rodeo'),
                    items: [for (final r in _rodeos) DropdownMenuItem(value: r.id, child: Text(r.nombre))],
                    onChanged: (v) => setState(() => _rodeoId = v),
                  ),
                ],
                sep,
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _dosis,
                      decoration: InputDecoration(
                        labelText: _masiva ? 'Dosis por animal' : 'Dosis',
                        suffixText: p?.unidad ?? 'ml',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = leerNumero(v);
                        return (n == null || n <= 0) ? 'Inválida' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: DropdownButtonFormField<Via?>(
                      initialValue: _via,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Vía'),
                      items: [
                        const DropdownMenuItem<Via?>(value: null, child: Text('—')),
                        for (final v in Via.values) DropdownMenuItem<Via?>(value: v, child: Text(v.etiqueta)),
                      ],
                      onChanged: (v) => setState(() => _via = v),
                    ),
                  ),
                ],
              ),
              sep,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CampoFecha(
                      etiqueta: 'Fecha de aplicación',
                      valor: _fecha,
                      alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: CampoFecha(
                      etiqueta: 'Próxima dosis (opcional)',
                      valor: _proxima,
                      opcional: true,
                      primera: _fecha.add(const Duration(days: 1)),
                      ultima: DateTime.now().add(const Duration(days: 730)),
                      alCambiar: (d) => setState(() => _proxima = d),
                    ),
                  ),
                ],
              ),
              if (_tipo == TipoEvento.tratamiento) ...[
                sep,
                TextFormField(
                  controller: _diagnostico,
                  decoration: const InputDecoration(labelText: 'Diagnóstico', hintText: 'Neumonía, mastitis, cojera…'),
                  textCapitalization: TextCapitalization.sentences,
                ),
              ],
              sep,
              TextFormField(
                controller: _aplicadoPor,
                decoration: const InputDecoration(labelText: 'Aplicado por (opcional)'),
                textCapitalization: TextCapitalization.words,
              ),
              sep,
              TextFormField(
                controller: _observacion,
                decoration: const InputDecoration(labelText: 'Observación (opcional)'),
                minLines: 1,
                maxLines: 3,
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Registrar aplicación', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}

/// Alta de un producto en el botiquín. Devuelve el producto creado o null.
Future<Producto?> mostrarNuevoProducto(BuildContext context, ApiClient api) {
  return showDialog<Producto>(context: context, builder: (_) => _DialogoProducto(api: api));
}

class _DialogoProducto extends StatefulWidget {
  const _DialogoProducto({required this.api});

  final ApiClient api;

  @override
  State<_DialogoProducto> createState() => _DialogoProductoState();
}

class _DialogoProductoState extends State<_DialogoProducto> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _principio = TextEditingController();
  final _retiroCarne = TextEditingController(text: '0');
  final _retiroLeche = TextEditingController(text: '0');
  final _retiroHuevo = TextEditingController(text: '0');
  final _costo = TextEditingController();
  TipoProducto _tipo = TipoProducto.vacuna;
  String _unidad = 'ml';
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_nombre, _principio, _retiroCarne, _retiroLeche, _retiroHuevo, _costo]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _dias(String? v) {
    final n = int.tryParse(v?.trim() ?? '');
    return (n == null || n < 0 || n > 365) ? '0 a 365' : null;
  }

  Future<void> _crear() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('/api/sanidad/productos', {
        'nombre': _nombre.text.trim(),
        'tipo': _tipo.codigo,
        if (_principio.text.trim().isNotEmpty) 'principioActivo': _principio.text.trim(),
        'unidad': _unidad,
        'retiroCarneDias': int.parse(_retiroCarne.text.trim()),
        'retiroLecheDias': int.parse(_retiroLeche.text.trim()),
        'retiroHuevoDias': int.parse(_retiroHuevo.text.trim()),
        'costoUnidadUsd': ?leerNumero(_costo.text),
      });
      if (mounted) Navigator.of(context).pop(Producto.desdeJson(r as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = e.mensaje;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const sep = SizedBox(height: AgroEspacio.m);
    return AlertDialog(
      title: const Text('Nuevo producto'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nombre,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nombre comercial', hintText: 'Ivomec 1 %'),
                validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
              ),
              sep,
              DropdownButtonFormField<TipoProducto>(
                initialValue: _tipo,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [for (final x in TipoProducto.values) DropdownMenuItem(value: x, child: Text(x.etiqueta))],
                onChanged: (v) => setState(() => _tipo = v ?? _tipo),
              ),
              sep,
              TextFormField(
                controller: _principio,
                decoration: const InputDecoration(labelText: 'Principio activo (opcional)', hintText: 'Ivermectina'),
              ),
              sep,
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _retiroCarne,
                    decoration: const InputDecoration(labelText: 'Retiro carne', suffixText: 'días'),
                    keyboardType: TextInputType.number,
                    validator: _dias,
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _retiroLeche,
                    decoration: const InputDecoration(labelText: 'Retiro leche', suffixText: 'días'),
                    keyboardType: TextInputType.number,
                    validator: _dias,
                  ),
                ),
              ]),
              sep,
              TextFormField(
                controller: _retiroHuevo,
                decoration: const InputDecoration(
                    labelText: 'Retiro huevo', suffixText: 'días', helperText: 'Aves y patos de postura'),
                keyboardType: TextInputType.number,
                validator: _dias,
              ),
              const SizedBox(height: AgroEspacio.xs),
              Text('Lo indica la etiqueta del producto. La app no deja vender el animal (ni los huevos) antes de que '
                  'termine.',
                  style: Theme.of(context).textTheme.bodySmall),
              sep,
              Row(children: [
                Expanded(
                  child: TextFormField(
                    controller: _costo,
                    decoration: InputDecoration(labelText: 'Costo (opcional)', prefixText: 'USD ', suffixText: '/ $_unidad'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                SizedBox(
                  width: 110,
                  child: DropdownButtonFormField<String>(
                    initialValue: _unidad,
                    decoration: const InputDecoration(labelText: 'Unidad'),
                    items: [for (final u in ['ml', 'dosis', 'g', 'tableta']) DropdownMenuItem(value: u, child: Text(u))],
                    onChanged: (v) => setState(() => _unidad = v ?? _unidad),
                  ),
                ),
              ]),
              if (_error != null) ...[sep, MensajeError(_error!)],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _crear, child: const Text('Crear')),
      ],
    );
  }
}
