import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'modelos.dart';

/// Editar el precio de referencia del kilo en pie (USD/kg), general y por categoría.
/// Devuelve true si se guardó.
Future<bool> mostrarPreciosKilo(BuildContext context, {required ApiClient api}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _PreciosKilo(api: api),
  );
  return r ?? false;
}

class _PreciosKilo extends StatefulWidget {
  const _PreciosKilo({required this.api});

  final ApiClient api;

  @override
  State<_PreciosKilo> createState() => _PreciosKiloState();
}

class _PreciosKiloState extends State<_PreciosKilo> {
  final _form = GlobalKey<FormState>();
  List<PrecioKg>? _precios;
  final _campos = <String, TextEditingController>{};
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _campos.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final l = await widget.api.get('/api/precios-referencia') as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _precios = [for (final p in l) PrecioKg.desdeJson(p as Map<String, dynamic>)];
        for (final p in _precios!) {
          _campos[p.categoria] = TextEditingController(text: p.usdKg == null ? '' : formatearMonto(p.usdKg!));
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.api.put('/api/precios-referencia', {
        'precios': [
          for (final p in _precios!) {'categoria': p.categoria, 'usdKg': leerNumero(_campos[p.categoria]!.text)},
        ],
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final precios = _precios;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Precio del kilo en pie', style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.xs),
              Text(
                'Con esto se estima cuánto vale cada animal (peso × precio). '
                'Las categorías vacías usan el precio general.',
                style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AgroEspacio.l),
              if (precios == null && _error == null) const Center(child: CircularProgressIndicator()),
              if (precios != null)
                Wrap(
                  spacing: AgroEspacio.m,
                  runSpacing: AgroEspacio.m,
                  children: [
                    for (final p in precios)
                      SizedBox(
                        width: p.categoria == 'GENERAL' ? double.infinity : 150,
                        child: TextFormField(
                          controller: _campos[p.categoria],
                          decoration: InputDecoration(labelText: p.etiqueta, suffixText: 'USD/kg'),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return null;
                            final n = leerNumero(v);
                            return (n == null || n <= 0 || n >= 100) ? 'No válido' : null;
                          },
                        ),
                      ),
                  ],
                ),
              if (_error != null) ...[const SizedBox(height: AgroEspacio.m), MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar precios', cargando: _enviando || precios == null, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}

/// Precio de compra o valor de inventario de un animal. Devuelve la economía recalculada.
Future<EconomiaAnimal?> mostrarCostoInicial(BuildContext context,
    {required ApiClient api, required String animalId, required bool esCompra, double? actual}) async {
  final campo = TextEditingController(text: actual == null ? '' : formatearMonto(actual));
  final clave = GlobalKey<FormState>();
  String? error;
  final r = await showDialog<EconomiaAnimal>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setEstado) => AlertDialog(
        title: Text(esCompra ? 'Precio de compra' : 'Valor de inventario'),
        content: Form(
          key: clave,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(esCompra
                  ? 'Lo que pagaste por el animal. Es la base de su costo.'
                  : 'Lo que valía el animal cuando lo registraste. Es la base de su costo.'),
              const SizedBox(height: AgroEspacio.m),
              TextFormField(
                controller: campo,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Monto', suffixText: 'USD'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) {
                  final n = leerNumero(v ?? '');
                  return (n == null || n < 0 || n > 1000000) ? 'Monto no válido' : null;
                },
              ),
              if (error != null) ...[const SizedBox(height: AgroEspacio.s), MensajeError(error!)],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
            onPressed: () async {
              if (!clave.currentState!.validate()) return;
              try {
                final j = await api.put('/api/animales/$animalId/costo-inicial', {'costoUsd': leerNumero(campo.text)});
                if (ctx.mounted) Navigator.pop(ctx, EconomiaAnimal.desdeJson(j as Map<String, dynamic>));
              } on ApiException catch (e) {
                setEstado(() => error = e.mensaje);
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    ),
  );
  campo.dispose();
  return r;
}
