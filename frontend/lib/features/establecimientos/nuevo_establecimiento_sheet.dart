import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/tema.dart';
import 'establecimiento.dart';

/// Hoja inferior con el formulario de alta. Devuelve el establecimiento creado o null.
Future<Establecimiento?> mostrarNuevoEstablecimiento(BuildContext context, ApiClient api) {
  return showModalBottomSheet<Establecimiento>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _FormularioEstablecimiento(api: api),
  );
}

class _FormularioEstablecimiento extends StatefulWidget {
  const _FormularioEstablecimiento({required this.api});

  final ApiClient api;

  @override
  State<_FormularioEstablecimiento> createState() => _FormularioEstablecimientoState();
}

class _FormularioEstablecimientoState extends State<_FormularioEstablecimiento> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _municipio = TextEditingController();
  final _superficie = TextEditingController();
  final _runsai = TextEditingController();

  late final Future<List<TipoBioma>> _biomas = _cargarBiomas();
  int? _biomaId;
  String? _estado;
  bool _enviando = false;
  String? _error;

  Future<List<TipoBioma>> _cargarBiomas() async {
    final datos = await widget.api.get('/api/tipos-bioma') as List<dynamic>;
    return datos.map((b) => TipoBioma.desdeJson(b as Map<String, dynamic>)).toList();
  }

  @override
  void dispose() {
    for (final c in [_nombre, _municipio, _superficie, _runsai]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _numero(String s) => double.tryParse(s.trim().replaceAll('.', '').replaceAll(',', '.'));

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/api/establecimientos', {
        'nombre': _nombre.text.trim(),
        'tipoBiomaId': ?_biomaId,
        'estado': ?_estado,
        if (_municipio.text.trim().isNotEmpty) 'municipio': _municipio.text.trim(),
        if (_superficie.text.trim().isNotEmpty) 'superficieHa': _numero(_superficie.text),
        if (_runsai.text.trim().isNotEmpty) 'codigoRunsai': _runsai.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(Establecimiento.desdeJson(r as Map<String, dynamic>));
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
              Text('Nuevo establecimiento', style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.l),
              TextFormField(
                controller: _nombre,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Hato La Esperanza'),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v?.trim().isEmpty ?? true) ? 'Campo requerido' : null,
              ),
              separador,
              FutureBuilder<List<TipoBioma>>(
                future: _biomas,
                builder: (_, snap) => DropdownButtonFormField<int>(
                  initialValue: _biomaId,
                  decoration: InputDecoration(
                    labelText: 'Bioma / zona',
                    helperText: snap.hasError ? 'No se pudo cargar el catálogo' : null,
                  ),
                  items: [
                    for (final b in snap.data ?? const <TipoBioma>[])
                      DropdownMenuItem(value: b.id, child: Text(b.nombre)),
                  ],
                  onChanged: (v) => setState(() => _biomaId = v),
                ),
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _estado,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Estado'),
                      items: [
                        for (final e in estadosVenezuela) DropdownMenuItem(value: e, child: Text(e)),
                      ],
                      onChanged: (v) => setState(() => _estado = v),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _municipio,
                      decoration: const InputDecoration(labelText: 'Municipio'),
                      textCapitalization: TextCapitalization.words,
                    ),
                  ),
                ],
              ),
              separador,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _superficie,
                      decoration: const InputDecoration(labelText: 'Superficie', suffixText: 'ha'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = _numero(v);
                        return (n == null || n < 0) ? 'Número no válido' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _runsai,
                      decoration: const InputDecoration(labelText: 'Código RUNSAI'),
                      textCapitalization: TextCapitalization.characters,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                separador,
                Text(_error!, style: TextStyle(color: esquema.error)),
              ],
              const SizedBox(height: AgroEspacio.l),
              FilledButton(
                onPressed: _enviando ? null : _guardar,
                child: _enviando
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : const Text('Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
