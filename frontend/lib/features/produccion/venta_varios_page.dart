import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../offline/barra_sincronizacion.dart';
import '../sanidad/guias.dart';
import 'modelos.dart';

/// Cómo se fija el precio de una venta de varios animales.
enum ModoPrecio {
  total('Precio total'),
  porKilo('Por kilo'),
  porAnimal('Por animal');

  const ModoPrecio(this.etiqueta);
  final String etiqueta;
}

/// Reparte el precio como el backend (VentaVariosService.repartir), para la vista previa.
/// Devuelve un precio por animal (null = sin precio).
List<double?> repartirPrecio(ModoPrecio modo, double? precio, List<double?> pesos, List<double?> porAnimal) {
  switch (modo) {
    case ModoPrecio.porAnimal:
      return porAnimal;
    case ModoPrecio.porKilo:
      return [for (final p in pesos) (precio == null || p == null) ? null : _redondear(p * precio)];
    case ModoPrecio.total:
      if (precio == null || pesos.isEmpty) return List.filled(pesos.length, null);
      final porPeso = pesos.every((p) => p != null);
      final kg = porPeso ? pesos.fold<double>(0, (s, p) => s + p!) : 0.0;
      final r = <double?>[];
      var asignado = 0.0;
      for (var i = 0; i < pesos.length; i++) {
        final v = i == pesos.length - 1
            ? _redondear(precio - asignado)
            : _redondear(porPeso ? precio * pesos[i]! / kg : precio / pesos.length);
        asignado += v;
        r.add(v);
      }
      return r;
  }
}

double _redondear(double v) => (v * 100).roundToDouble() / 100;

/// Venta de varios animales de una vez (un despacho al matadero o a un comprador),
/// normalmente los que ampara una guía SIGMAV. Todo o nada: si uno no se puede
/// vender, el servidor no registra ninguno y dice cuál fue. Devuelve true si se
/// registró (o quedó en cola sin señal).
class VentaVariosPage extends StatefulWidget {
  const VentaVariosPage({
    super.key,
    required this.api,
    required this.establecimientoId,
    required this.animales,
    this.guia,
  });

  final ApiClient api;
  final String establecimientoId;
  final List<AnimalRef> animales;
  final Guia? guia;

  @override
  State<VentaVariosPage> createState() => _VentaVariosPageState();
}

class _VentaVariosPageState extends State<VentaVariosPage> {
  final _form = GlobalKey<FormState>();
  final String _id = uuidV4();
  final _precio = TextEditingController();
  final _comprador = TextEditingController();
  final _numeroGuia = TextEditingController();
  late final List<TextEditingController> _pesos = [for (final _ in widget.animales) TextEditingController()];
  late final List<TextEditingController> _precios = [for (final _ in widget.animales) TextEditingController()];
  late final List<bool> _incluidos = List.filled(widget.animales.length, true);

  ModoPrecio _modo = ModoPrecio.total;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in [_precio, ..._pesos, ..._precios]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_precio, _comprador, _numeroGuia, ..._pesos, ..._precios]) {
      c.dispose();
    }
    super.dispose();
  }

  List<int> get _elegidos => [for (var i = 0; i < widget.animales.length; i++) if (_incluidos[i]) i];

  List<double?> get _vistaPrevia => repartirPrecio(
        _modo,
        leerNumero(_precio.text),
        [for (final i in _elegidos) leerNumero(_pesos[i].text)],
        [for (final i in _elegidos) leerNumero(_precios[i].text)],
      );

  String? _positivo(String? v, {bool requerido = false, double max = 1000000, String mensaje = 'Requerido'}) {
    if (v == null || v.trim().isEmpty) return requerido ? mensaje : null;
    final n = leerNumero(v);
    return (n == null || n <= 0 || n > max) ? 'Valor no válido' : null;
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_elegidos.isEmpty) {
      setState(() => _error = 'Elige al menos un animal');
      return;
    }
    if (!_form.currentState!.validate()) return;
    final precio = leerNumero(_precio.text);
    final cuerpo = <String, dynamic>{
      'id': _id,
      'fecha': instanteIso(_fecha),
      'animales': [
        for (final i in _elegidos)
          {
            'animalId': widget.animales[i].id,
            'pesoKg': ?leerNumero(_pesos[i].text),
            if (_modo == ModoPrecio.porAnimal) 'precioUsd': ?leerNumero(_precios[i].text),
          },
      ],
      if (_modo == ModoPrecio.total) 'precioTotalUsd': ?precio,
      if (_modo == ModoPrecio.porKilo) 'precioKgUsd': ?precio,
      if (_comprador.text.trim().isNotEmpty) 'comprador': _comprador.text.trim(),
      'guiaId': ?widget.guia?.id,
      if (widget.guia == null && _numeroGuia.text.trim().isNotEmpty) 'guiaMovilizacion': _numeroGuia.text.trim(),
    };
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/ventas-animales',
        cuerpo,
        descripcion: 'Venta de ${_elegidos.length} animales'
            '${widget.guia == null ? '' : ' · guía ${widget.guia!.numero}'}',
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
    final previa = _vistaPrevia;
    final total = previa.whereType<double>().fold<double>(0, (s, p) => s + p);
    final kg = _elegidos.map((i) => leerNumero(_pesos[i].text) ?? 0).fold<double>(0, (s, p) => s + p);
    final g = widget.guia;

    return PantallaHierbas(
      titulo: 'Vender varios',
      subtitulo: g == null ? null : 'Guía ${g.numero} · ${g.destino}',
      cuerpo: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
          children: [
            PanelVidrio(
              padding: const EdgeInsets.all(AgroEspacio.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CampoFecha(
                  etiqueta: 'Fecha de la venta',
                  valor: _fecha,
                  primera: g?.emitida,
                  ultima: DateTime.now(),
                  alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
                ),
                sep,
                SegmentedButton<ModoPrecio>(
                  segments: [for (final m in ModoPrecio.values) ButtonSegment(value: m, label: Text(m.etiqueta))],
                  selected: {_modo},
                  onSelectionChanged: (s) => setState(() => _modo = s.first),
                ),
                sep,
                if (_modo != ModoPrecio.porAnimal) ...[
                  TextFormField(
                    controller: _precio,
                    decoration: InputDecoration(
                      labelText: _modo == ModoPrecio.total ? 'Precio total' : 'Precio por kilo en pie',
                      prefixText: 'USD ',
                      helperText: _modo == ModoPrecio.total
                          ? 'Se reparte por peso si pesas a todos; si no, en partes iguales'
                          : 'Hace falta el peso de cada animal',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) => _positivo(v, requerido: true, max: _modo == ModoPrecio.porKilo ? 100 : 1000000,
                        mensaje: 'Indica el precio'),
                  ),
                  sep,
                ],
                TextFormField(
                  controller: _comprador,
                  decoration: const InputDecoration(labelText: 'Comprador (opcional)'),
                  textCapitalization: TextCapitalization.words,
                ),
                if (g == null) ...[
                  sep,
                  TextFormField(
                    controller: _numeroGuia,
                    decoration: InputDecoration(
                      labelText: widget.api.exigirGuiaVenta ? 'N° de guía SIGMAV' : 'N° de guía SIGMAV (opcional)',
                      helperText: widget.api.exigirGuiaVenta ? 'La cuenta exige la guía en las ventas' : null,
                    ),
                    textCapitalization: TextCapitalization.characters,
                    validator: (v) => widget.api.exigirGuiaVenta && (v?.trim().isEmpty ?? true)
                        ? 'Escribe el número de la guía'
                        : null,
                  ),
                ],
              ]),
            ),
            const SizedBox(height: AgroEspacio.l),
            Text('Animales', style: t.titleMedium),
            Text(
              '${_elegidos.length} de ${widget.animales.length} · ${formatearNumero(kg)} kg · '
              'USD ${formatearMonto(total)}',
              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
            ),
            const SizedBox(height: AgroEspacio.s),
            for (var i = 0; i < widget.animales.length; i++) ...[
              FilaTranslucida(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, AgroEspacio.s, AgroEspacio.m, AgroEspacio.s),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Checkbox(
                      value: _incluidos[i],
                      semanticLabel: 'Incluir ${widget.animales[i].identificacion}',
                      onChanged: (v) => setState(() => _incluidos[i] = v ?? false),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(widget.animales[i].titulo, style: t.titleSmall),
                        if (_incluidos[i] && _modo != ModoPrecio.porAnimal)
                          Text(
                            switch (previa[_elegidos.indexOf(i)]) {
                              null => 'Sin precio',
                              final p => 'USD ${formatearMonto(p)}',
                            },
                            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                          ),
                      ]),
                    ),
                    SizedBox(
                      width: 96,
                      child: TextFormField(
                        controller: _pesos[i],
                        enabled: _incluidos[i],
                        decoration: const InputDecoration(labelText: 'Peso', suffixText: 'kg', isDense: true),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        validator: (v) => !_incluidos[i]
                            ? null
                            : _positivo(v, requerido: _modo == ModoPrecio.porKilo, max: 2500, mensaje: 'Falta'),
                      ),
                    ),
                    if (_modo == ModoPrecio.porAnimal) ...[
                      const SizedBox(width: AgroEspacio.s),
                      SizedBox(
                        width: 104,
                        child: TextFormField(
                          controller: _precios[i],
                          enabled: _incluidos[i],
                          decoration: const InputDecoration(labelText: 'Precio', prefixText: 'USD ', isDense: true),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) => !_incluidos[i] ? null : _positivo(v),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: AgroEspacio.s),
            ],
            if (_error != null) ...[sep, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            BotonPrincipal(
              texto: 'Vender ${_elegidos.length} ${_elegidos.length == 1 ? 'animal' : 'animales'}',
              cargando: _enviando,
              alPresionar: _guardar,
            ),
          ],
        ),
      ),
    );
  }
}
