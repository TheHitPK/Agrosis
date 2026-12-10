import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../offline/barra_sincronizacion.dart';
import 'modelos.dart';

/// Alta de un bovino. Devuelve la ficha creada, o null si se canceló o quedó
/// en cola sin señal (la lista del hato la muestra como pendiente).
Future<AnimalDetalle?> mostrarNuevoAnimal(
  BuildContext context, {
  required ApiClient api,
  required String establecimientoId,
  required bool puedeCrearRodeos,
  int? especieId,
}) {
  return showModalBottomSheet<AnimalDetalle>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (_) => _FormularioAnimal(
        api: api, establecimientoId: establecimientoId, puedeCrearRodeos: puedeCrearRodeos, especieId: especieId),
  );
}

class _FormularioAnimal extends StatefulWidget {
  const _FormularioAnimal(
      {required this.api, required this.establecimientoId, required this.puedeCrearRodeos, this.especieId});

  final ApiClient api;
  final String establecimientoId;
  final bool puedeCrearRodeos;

  /// Ya elegida en "Agregar": no se vuelve a preguntar.
  final int? especieId;

  @override
  State<_FormularioAnimal> createState() => _FormularioAnimalState();
}

class _FormularioAnimalState extends State<_FormularioAnimal> {
  final _form = GlobalKey<FormState>();
  /// Lo genera la app: el alta puede quedar en cola sin señal y reenviarse sin duplicar.
  final String _id = uuidV4();
  final _identificacion = TextEditingController();
  final _nombre = TextEditingController();
  final _peso = TextEditingController();
  final _partosPrevios = TextEditingController();
  final _costo = TextEditingController();

  Sexo _sexo = Sexo.h;
  late int _especieId = widget.especieId ?? 1;
  Origen _origen = Origen.inventarioInicial;
  int? _razaId;
  String? _rodeoId;
  DateTime? _nacimiento;
  DateTime _ingreso = DateTime.now();
  String? _errorNacimiento;

  List<Raza> _razas = const [];
  List<Rodeo> _rodeos = const [];
  bool _enviando = false;
  String? _error;

  String get _ruta => '/api/establecimientos/${widget.establecimientoId}';

  @override
  void initState() {
    super.initState();
    _cargarCatalogos();
  }

  Future<void> _cargarCatalogos() async {
    try {
      final r = await Future.wait(
          [widget.api.leer('/api/razas?especieId=$_especieId'), widget.api.leer('$_ruta/rodeos')]);
      if (!mounted) return;
      setState(() {
        _razaId = null;
        _razas = [for (final x in r[0] as List<dynamic>) Raza.desdeJson(x as Map<String, dynamic>)];
        _rodeos = [for (final x in r[1] as List<dynamic>) Rodeo.desdeJson(x as Map<String, dynamic>)];
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  @override
  void dispose() {
    for (final c in [_identificacion, _nombre, _peso, _partosPrevios, _costo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _nuevoRodeo() async {
    final creado = await showDialog<Rodeo>(context: context, builder: (_) => _DialogoRodeo(api: widget.api, ruta: _ruta));
    if (creado != null && mounted) {
      setState(() {
        _rodeos = [..._rodeos, creado]..sort((a, b) => a.nombre.compareTo(b.nombre));
        _rodeoId = creado.id;
      });
    }
  }

  Future<void> _guardar() async {
    setState(() {
      _error = null;
      _errorNacimiento =
          _origen == Origen.nacimiento && _nacimiento == null ? 'Requerida para animales nacidos en la finca' : null;
    });
    if (!_form.currentState!.validate() || _errorNacimiento != null) return;

    setState(() => _enviando = true);
    try {
      final peso = _numero(_peso.text);
      final identificacion = _identificacion.text.trim().toUpperCase();
      final r = await widget.api.enviarConCola('$_ruta/animales', {
        'id': _id,
        'identificacion': identificacion,
        if (_nombre.text.trim().isNotEmpty) 'nombre': _nombre.text.trim(),
        'sexo': _sexo.codigo,
        'especieId': _especieId,
        'origen': _origen.codigo,
        'razaId': ?_razaId,
        'rodeoId': ?_rodeoId,
        if (_nacimiento != null) 'fechaNacimiento': fechaIso(_nacimiento!),
        if (_origen != Origen.nacimiento) 'fechaIngreso': instanteIso(_ingreso),
        'pesoKg': ?peso,
        if (_pidePartosPrevios && _partosPrevios.text.trim().isNotEmpty)
          'partosPrevios': int.parse(_partosPrevios.text.trim()),
        if (_pideCosto && _costo.text.trim().isNotEmpty) 'costoInicialUsd': _numero(_costo.text),
      }, descripcion: 'Alta de $identificacion', animalId: _id);
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(AnimalDetalle.desdeJson(respuesta as Map<String, dynamic>));
        case EnCola():
          // Queda en el teléfono; la lista del hato lo muestra como pendiente.
          avisarEnCola(context);
          Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Una vaca adulta de inventario o compra ya parió antes: sin este dato saldría como novilla.
  bool get _pidePartosPrevios => _sexo == Sexo.h && _origen != Origen.nacimiento;

  /// Para el costo y la ganancia del animal. Solo quien ve finanzas (ADMIN/GERENTE) lo carga.
  bool get _pideCosto => widget.puedeCrearRodeos && _origen != Origen.nacimiento;

  static double? _numero(String s) => leerNumero(s);

  static const _nombreEspecie = {1: 'bovino', 2: 'cerdo', 3: 'caprino', 4: 'ovino'};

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
              Text(widget.especieId == null ? 'Nuevo animal' : 'Nuevo ${_nombreEspecie[_especieId]}',
                  style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.l),
              if (widget.especieId == null)
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Bovino')),
                  ButtonSegment(value: 2, label: Text('Cerdo')),
                  ButtonSegment(value: 3, label: Text('Cabra')),
                  ButtonSegment(value: 4, label: Text('Oveja')),
                ],
                selected: {_especieId},
                onSelectionChanged: (s) {
                  setState(() => _especieId = s.first);
                  _cargarCatalogos();
                },
                showSelectedIcon: false,
              ),
              if (_especieId == 2) ...[
                const SizedBox(height: AgroEspacio.xs),
                Text('Uno por uno, con arete: cerdas, verracos o pocos cerdos. Los grupos de engorde van por lote.',
                    style: t.bodySmall),
              ],
              const SizedBox(height: AgroEspacio.m),
              SegmentedButton<Sexo>(
                segments: [
                  for (final s in Sexo.values) ButtonSegment(value: s, label: Text(s.etiqueta), icon: Icon(s.icono)),
                ],
                selected: {_sexo},
                onSelectionChanged: (s) => setState(() => _sexo = s.first),
                showSelectedIcon: false,
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _identificacion,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Identificación', hintText: 'Arete / caravana'),
                      textCapitalization: TextCapitalization.characters,
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerida' : null,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _nombre,
                      decoration: const InputDecoration(labelText: 'Nombre (opcional)'),
                      textCapitalization: TextCapitalization.words,
                    ),
                  ),
                ],
              ),
              separador,
              DropdownButtonFormField<Origen>(
                initialValue: _origen,
                decoration: const InputDecoration(labelText: 'Origen'),
                items: [for (final o in Origen.values) DropdownMenuItem(value: o, child: Text(o.etiqueta))],
                onChanged: (v) => setState(() => _origen = v ?? _origen),
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CampoFecha(
                      etiqueta: _origen == Origen.nacimiento ? 'Fecha de nacimiento' : 'Nacimiento (opcional)',
                      valor: _nacimiento,
                      error: _errorNacimiento,
                      opcional: _origen != Origen.nacimiento,
                      alCambiar: (d) => setState(() {
                        _nacimiento = d;
                        _errorNacimiento = null;
                      }),
                    ),
                  ),
                  if (_origen != Origen.nacimiento) ...[
                    const SizedBox(width: AgroEspacio.m),
                    Expanded(
                      child: CampoFecha(
                        etiqueta: _origen == Origen.compra ? 'Fecha de compra' : 'Fecha de registro',
                        valor: _ingreso,
                        primera: _nacimiento,
                        alCambiar: (d) => setState(() => _ingreso = d ?? _ingreso),
                      ),
                    ),
                  ],
                ],
              ),
              separador,
              DropdownButtonFormField<int>(
                initialValue: _razaId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Raza'),
                items: [for (final r in _razas) DropdownMenuItem(value: r.id, child: Text(r.nombre))],
                onChanged: (v) => setState(() => _razaId = v),
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _rodeoId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Rodeo'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Sin rodeo')),
                        for (final r in _rodeos)
                          DropdownMenuItem<String?>(value: r.id, child: Text('${r.nombre} · ${r.proposito.etiqueta}')),
                      ],
                      onChanged: (v) => setState(() => _rodeoId = v),
                    ),
                  ),
                  if (widget.puedeCrearRodeos) ...[
                    const SizedBox(width: AgroEspacio.s),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: IconButton.filledTonal(
                        tooltip: 'Nuevo rodeo',
                        onPressed: _nuevoRodeo,
                        icon: const Icon(Icons.add),
                      ),
                    ),
                  ],
                ],
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _peso,
                      decoration: InputDecoration(
                        labelText: _origen == Origen.nacimiento ? 'Peso al nacer (opcional)' : 'Peso actual (opcional)',
                        suffixText: 'kg',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = _numero(v);
                        return (n == null || n <= 0 || n > 2500) ? 'Peso no válido' : null;
                      },
                    ),
                  ),
                  if (_pidePartosPrevios) ...[
                    const SizedBox(width: AgroEspacio.m),
                    Expanded(
                      child: TextFormField(
                        controller: _partosPrevios,
                        decoration: const InputDecoration(
                          labelText: 'Partos previos',
                          helperText: 'Antes de llegar a la finca',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          final n = int.tryParse(v.trim());
                          return (n == null || n < 0 || n > 25) ? 'Entre 0 y 25' : null;
                        },
                      ),
                    ),
                  ],
                ],
              ),
              if (_pideCosto) ...[
                separador,
                TextFormField(
                  controller: _costo,
                  decoration: InputDecoration(
                    labelText: _origen == Origen.compra ? 'Precio de compra (opcional)' : 'Valor del animal (opcional)',
                    helperText: _origen == Origen.compra
                        ? 'Lo que pagaste por él: es la base de su costo'
                        : 'Lo que vale hoy: es la base de su costo',
                    suffixText: 'USD',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = _numero(v);
                    return (n == null || n < 0 || n > 1000000) ? 'Monto no válido' : null;
                  },
                ),
              ],
              if (_error != null) ...[separador, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogoRodeo extends StatefulWidget {
  const _DialogoRodeo({required this.api, required this.ruta});

  final ApiClient api;
  final String ruta;

  @override
  State<_DialogoRodeo> createState() => _DialogoRodeoState();
}

class _DialogoRodeoState extends State<_DialogoRodeo> {
  final _nombre = TextEditingController();
  PropositoRodeo _proposito = PropositoRodeo.cria;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    if (_nombre.text.trim().isEmpty) {
      setState(() => _error = 'Indica un nombre');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('${widget.ruta}/rodeos', {
        'nombre': _nombre.text.trim(),
        'proposito': _proposito.codigo,
      });
      if (mounted) Navigator.of(context).pop(Rodeo.desdeJson(r as Map<String, dynamic>));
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
    return AlertDialog(
      title: const Text('Nuevo rodeo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nombre,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Vacas de ordeño'),
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AgroEspacio.m),
          DropdownButtonFormField<PropositoRodeo>(
            initialValue: _proposito,
            decoration: const InputDecoration(labelText: 'Propósito'),
            items: [for (final p in PropositoRodeo.values) DropdownMenuItem(value: p, child: Text(p.etiqueta))],
            onChanged: (v) => setState(() => _proposito = v ?? _proposito),
          ),
          if (_error != null) ...[const SizedBox(height: AgroEspacio.m), MensajeError(_error!)],
        ],
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _crear, child: const Text('Crear')),
      ],
    );
  }
}
