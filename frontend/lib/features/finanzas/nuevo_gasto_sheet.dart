import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../establecimientos/establecimiento.dart';
import 'factura.dart';
import 'imputacion.dart';
import 'modelos.dart';

/// Registro de un gasto (factura de compra). Devuelve el gasto creado o null.
Future<Gasto?> mostrarNuevoGasto(
  BuildContext context, {
  required ApiClient api,
  required List<Establecimiento> fincas,
  String? fincaInicial,
}) {
  return showModalBottomSheet<Gasto>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (_) => _FormularioGasto(api: api, fincas: fincas, fincaInicial: fincaInicial),
  );
}

/// Una línea editable de la factura.
class _Linea {
  final descripcion = TextEditingController();
  final cantidad = TextEditingController(text: '1');
  final precio = TextEditingController();
  CategoriaGasto categoria = CategoriaGasto.alimento;
  int iva = 0;

  /// Null = toda la finca.
  OpcionDestino? destino;

  double get monto {
    final c = leerNumero(cantidad.text) ?? 0;
    final p = leerNumero(precio.text) ?? 0;
    return c * p * (1 + iva / 100);
  }

  void dispose() {
    descripcion.dispose();
    cantidad.dispose();
    precio.dispose();
  }
}

class _FormularioGasto extends StatefulWidget {
  const _FormularioGasto({required this.api, required this.fincas, this.fincaInicial});

  final ApiClient api;
  final List<Establecimiento> fincas;
  final String? fincaInicial;

  @override
  State<_FormularioGasto> createState() => _FormularioGastoState();
}

class _FormularioGastoState extends State<_FormularioGasto> {
  final _form = GlobalKey<FormState>();
  final _numero = TextEditingController();
  final _control = TextEditingController();
  final _tasa = TextEditingController();
  final _observacion = TextEditingController();
  final _baseIgtf = TextEditingController();
  final List<_Linea> _lineas = [_Linea()];

  DateTime _fecha = DateTime.now();
  late String? _fincaId = widget.fincaInicial;
  Moneda _moneda = Moneda.usd;
  Contacto? _proveedor;
  List<Contacto> _proveedores = const [];
  bool _divisas = false;
  ArchivoFactura? _factura;
  bool _enviando = false;
  String? _error;

  /// Rodeos, animales, lotes y máquinas de la finca elegida (null = cargando o sin finca).
  List<OpcionDestino>? _destinos;

  @override
  void initState() {
    super.initState();
    _cargar();
    _cargarDestinos();
  }

  Future<void> _cargarDestinos() async {
    final finca = _fincaId;
    setState(() => _destinos = null);
    if (finca == null) return;
    try {
      final d = await cargarDestinos(widget.api, finca);
      if (mounted && _fincaId == finca) setState(() => _destinos = d);
    } on ApiException {
      // Imputar es opcional: sin la lista, las líneas van a toda la finca.
      if (mounted && _fincaId == finca) setState(() => _destinos = const []);
    }
  }

  void _cambiarFinca(String? id) {
    setState(() {
      _fincaId = id;
      for (final l in _lineas) {
        l.destino = null; // lo de otra finca no vale
      }
    });
    _cargarDestinos();
  }

  Future<void> _elegirDestino(_Linea l) async {
    final opciones = _destinos;
    if (opciones == null) return;
    final r = await elegirDestino(context, opciones, l.destino);
    if (r != null && mounted) setState(() => l.destino = r.valor);
  }

  Future<void> _adjuntar() async {
    final f = await elegirFactura(context);
    if (f != null && mounted) setState(() => _factura = f);
  }

  Future<void> _cargar() async {
    try {
      final r = await Future.wait([
        widget.api.get('/api/contactos?tipo=PROVEEDOR'),
        widget.api.get('/api/finanzas/tasa-reciente'),
      ]);
      if (!mounted) return;
      setState(() {
        _proveedores = [for (final c in r[0] as List<dynamic>) Contacto.desdeJson(c as Map<String, dynamic>)];
        final tasa = (r[1] as Map<String, dynamic>)['tasaBcv'] as num?;
        if (tasa != null && _tasa.text.isEmpty) _tasa.text = formatearNumero(tasa, decimales: 4);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  @override
  void dispose() {
    for (final c in [_numero, _control, _tasa, _observacion, _baseIgtf]) {
      c.dispose();
    }
    for (final l in _lineas) {
      l.dispose();
    }
    super.dispose();
  }

  double get _subtotal => _lineas.fold(0, (s, l) => s + l.monto);

  /// IGTF estimado (el que vale lo calcula el servidor).
  double get _igtf {
    if (!_divisas) return 0;
    final base = leerNumero(_baseIgtf.text) ?? _subtotal;
    return (base * alicuotaIgtf / 100 * 100).roundToDouble() / 100;
  }

  Future<void> _nuevoProveedor() async {
    final creado = await showDialog<Contacto>(context: context, builder: (_) => DialogoContacto(api: widget.api));
    if (creado != null && mounted) {
      setState(() {
        _proveedores = [..._proveedores, creado]..sort((a, b) => a.nombre.compareTo(b.nombre));
        _proveedor = creado;
      });
    }
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      String? texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final r = await widget.api.post('/api/finanzas/gastos', {
        'fecha': fechaIsoGasto(_fecha),
        'establecimientoId': ?_fincaId,
        'contactoId': ?_proveedor?.id,
        'numeroDocumento': ?texto(_numero),
        'numeroControl': ?texto(_control),
        'moneda': _moneda.codigo,
        if (_moneda == Moneda.ves) 'tasaBcv': leerNumero(_tasa.text),
        'observacion': ?texto(_observacion),
        'pagoDivisas': _divisas,
        if (_divisas) 'baseIgtf': ?leerNumero(_baseIgtf.text),
        'items': [
          for (final l in _lineas)
            {
              'descripcion': l.descripcion.text.trim(),
              'categoria': l.categoria.codigo,
              'cantidad': leerNumero(l.cantidad.text),
              'precioUnitario': leerNumero(l.precio.text),
              'alicuotaIva': l.iva,
              if (l.destino != null) ...{'destino': l.destino!.destino.codigo, 'destinoId': l.destino!.id},
            },
        ],
      });
      var gasto = Gasto.desdeJson(r as Map<String, dynamic>);
      final factura = _factura;
      if (factura != null) {
        try {
          gasto = await subirFactura(widget.api, gasto.id, factura);
        } on ApiException catch (e) {
          // El gasto ya quedó registrado: se avisa y la factura se puede adjuntar desde el detalle.
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('El gasto se guardó, pero la factura no se pudo subir: ${e.mensaje}'),
            ));
          }
        }
      }
      if (mounted) Navigator.of(context).pop(gasto);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  String? _validarPositivo(String? v, {bool cero = false}) {
    final n = leerNumero(v ?? '');
    if (n == null) return 'Requerido';
    if (cero ? n < 0 : n <= 0) return 'Inválido';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final tasa = leerNumero(_tasa.text);
    final igtf = _igtf;
    final total = _subtotal + igtf;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar gasto', style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.l),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CampoFecha(
                      etiqueta: 'Fecha',
                      valor: _fecha,
                      alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _fincaId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Finca'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('General de la empresa')),
                        for (final f in widget.fincas) DropdownMenuItem<String?>(value: f.id, child: Text(f.nombre)),
                      ],
                      onChanged: _cambiarFinca,
                    ),
                  ),
                ],
              ),
              sep,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<Contacto?>(
                      initialValue: _proveedor,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Proveedor (opcional)'),
                      items: [
                        const DropdownMenuItem<Contacto?>(value: null, child: Text('Sin proveedor')),
                        for (final p in _proveedores)
                          DropdownMenuItem<Contacto?>(value: p, child: Text(p.titulo, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _proveedor = v),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.s),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: IconButton.filledTonal(
                      tooltip: 'Nuevo proveedor',
                      onPressed: _nuevoProveedor,
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                    ),
                  ),
                ],
              ),
              sep,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _numero,
                      decoration: const InputDecoration(labelText: 'N° de factura (opcional)'),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _control,
                      decoration: const InputDecoration(labelText: 'N° de control (opcional)'),
                    ),
                  ),
                ],
              ),
              sep,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<Moneda>(
                    segments: [for (final m in Moneda.values) ButtonSegment(value: m, label: Text(m.etiqueta))],
                    selected: {_moneda},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => _moneda = s.first),
                  ),
                  if (_moneda == Moneda.ves) ...[
                    const SizedBox(width: AgroEspacio.m),
                    Expanded(
                      child: TextFormField(
                        controller: _tasa,
                        decoration: const InputDecoration(
                          labelText: 'Tasa BCV del día',
                          suffixText: 'Bs/USD',
                          isDense: true,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        validator: (v) => _moneda == Moneda.ves ? _validarPositivo(v) : null,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AgroEspacio.l),
              Text('Detalle', style: t.titleMedium),
              const SizedBox(height: AgroEspacio.s),
              for (var i = 0; i < _lineas.length; i++) _lineaForm(i),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _lineas.add(_Linea()..categoria = _lineas.last.categoria)),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar línea'),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pagado en divisas'),
                subtitle: const Text('Suma el IGTF ($alicuotaIgtf %) que cobra el proveedor'),
                value: _divisas,
                onChanged: (v) => setState(() => _divisas = v),
              ),
              if (_divisas)
                TextFormField(
                  controller: _baseIgtf,
                  decoration: InputDecoration(
                    labelText: 'Monto pagado en divisas (opcional)',
                    helperText: 'Vacío = todo el total. Si pagaste una parte en bolívares, pon solo lo de divisas.',
                    helperMaxLines: 2,
                    prefixText: '${_moneda.simbolo} ',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    if ((v ?? '').trim().isEmpty) return null;
                    final n = leerNumero(v!);
                    if (n == null || n <= 0) return 'Inválido';
                    if (n > _subtotal + 0.005) return 'No puede superar el total';
                    return null;
                  },
                ),
              sep,
              TextFormField(
                controller: _observacion,
                decoration: const InputDecoration(labelText: 'Observación (opcional)'),
                minLines: 1,
                maxLines: 3,
              ),
              sep,
              // Factura escaneada o PDF: se sube después de registrar el gasto.
              if (_factura == null)
                OutlinedButton.icon(
                  onPressed: _enviando ? null : _adjuntar,
                  icon: const Icon(Icons.attach_file_rounded),
                  label: const Text('Adjuntar foto o PDF de la factura'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                )
              else
                FilaTranslucida(
                  child: ListTile(
                    leading: Icon(_factura!.esPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
                    title: Text(_factura!.nombre, overflow: TextOverflow.ellipsis),
                    subtitle: const Text('Se sube al guardar'),
                    trailing: IconButton(
                      tooltip: 'Quitar factura',
                      onPressed: () => setState(() => _factura = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ),
              sep,
              // Total en vivo (y su equivalente en USD si es en bolívares).
              Container(
                padding: const EdgeInsets.all(AgroEspacio.m),
                decoration: BoxDecoration(
                  color: esquema.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
                ),
                child: Row(
                  children: [
                    Text('Total', style: t.titleMedium),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${_moneda.simbolo} ${formatearMonto(total)}',
                            style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                        if (igtf > 0)
                          Text(
                            'Incluye IGTF ${_moneda.simbolo} ${formatearMonto(igtf)}',
                            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                          ),
                        if (_moneda == Moneda.ves)
                          Text(
                            tasa == null || tasa <= 0
                                ? 'Indica la tasa para ver el equivalente'
                                : '≈ USD ${formatearMonto(total / tasa)}',
                            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar gasto', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }

  Widget _lineaForm(int i) {
    final l = _lineas[i];
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AgroEspacio.m),
      child: FilaTranslucida(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.m, AgroEspacio.xs, AgroEspacio.m),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: l.descripcion,
                      decoration: InputDecoration(labelText: 'Descripción', hintText: _pista(l.categoria), isDense: true),
                      textCapitalization: TextCapitalization.sentences,
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerida' : null,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.s),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<CategoriaGasto>(
                      initialValue: l.categoria,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Categoría', isDense: true),
                      items: [
                        for (final c in CategoriaGasto.values)
                          DropdownMenuItem(value: c, child: Text(c.etiqueta, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => l.categoria = v ?? l.categoria),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar línea',
                    onPressed: _lineas.length == 1
                        ? null
                        : () => setState(() {
                              _lineas.removeAt(i).dispose();
                            }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AgroEspacio.s),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: l.cantidad,
                      decoration: const InputDecoration(labelText: 'Cantidad', isDense: true),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      validator: _validarPositivo,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.s),
                  Expanded(
                    child: TextFormField(
                      controller: l.precio,
                      decoration: InputDecoration(
                        labelText: 'Precio unit.',
                        prefixText: '${_moneda.simbolo} ',
                        helperText: 'Sin IVA',
                        isDense: true,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      validator: (v) => _validarPositivo(v, cero: true),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.s),
                  SizedBox(
                    width: 104,
                    child: DropdownButtonFormField<int>(
                      initialValue: l.iva,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'IVA', isDense: true),
                      items: [
                        for (final a in alicuotasIva)
                          DropdownMenuItem(value: a, child: Text(a == 0 ? 'Exento' : '$a %')),
                      ],
                      onChanged: (v) => setState(() => l.iva = v ?? l.iva),
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.xs),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: AgroEspacio.m, top: AgroEspacio.xs),
                child: Row(children: [
                  // Imputar la línea a un rodeo, animal, lote o máquina (solo con finca elegida).
                  if (_fincaId != null)
                    Flexible(
                      child: TextButton.icon(
                        onPressed: _destinos == null ? null : () => _elegirDestino(l),
                        icon: Icon(l.destino?.destino.icono ?? Icons.home_work_outlined, size: 18),
                        label: Text(
                          l.destino == null ? 'Imputar a: toda la finca' : 'Imputar a: ${l.destino!.nombre}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Text('${_moneda.simbolo} ${formatearMonto(l.monto)}',
                      style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _pista(CategoriaGasto c) => switch (c) {
        CategoriaGasto.medicamentos => 'Ivermectina 1 % 500 ml',
        CategoriaGasto.veterinario => 'Palpación y consulta',
        CategoriaGasto.alimento => 'Sal mineral 25 kg',
        CategoriaGasto.manoDeObra => 'Pago semanal obreros',
        CategoriaGasto.combustible => 'Gasoil',
        _ => '',
      };
}

/// "2026-12-03" (fecha de calendario local, sin hora).
String fechaIsoGasto(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Alta rápida de un contacto: proveedor (gastos) o cliente (notas de entrega).
class DialogoContacto extends StatefulWidget {
  const DialogoContacto({super.key, required this.api, this.cliente = false});

  /// true = cliente que compra; false = proveedor.
  final bool cliente;

  final ApiClient api;

  @override
  State<DialogoContacto> createState() => _DialogoContactoState();
}

class _DialogoContactoState extends State<DialogoContacto> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _rif = TextEditingController();
  final _telefono = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_nombre, _rif, _telefono]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _crear() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('/api/contactos', {
        'tipo': widget.cliente ? 'CLIENTE' : 'PROVEEDOR',
        'nombre': _nombre.text.trim(),
        if (_rif.text.trim().isNotEmpty) 'rif': _rif.text.trim(),
        if (_telefono.text.trim().isNotEmpty) 'telefono': _telefono.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(Contacto.desdeJson(r as Map<String, dynamic>));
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
      title: Text(widget.cliente ? 'Nuevo cliente' : 'Nuevo proveedor'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nombre,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Agropecuaria El Llano'),
              textCapitalization: TextCapitalization.words,
              validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
            ),
            const SizedBox(height: AgroEspacio.m),
            TextFormField(
              controller: _rif,
              decoration: const InputDecoration(labelText: 'RIF (opcional)', hintText: 'J-12345678-9'),
              textCapitalization: TextCapitalization.characters,
              validator: (v) {
                final s = v?.trim() ?? '';
                return s.isEmpty || RegExp(r'^[VEJPGvejpg]-?\d{8}-?\d$').hasMatch(s) ? null : 'Formato: J-12345678-9';
              },
            ),
            const SizedBox(height: AgroEspacio.m),
            TextFormField(
              controller: _telefono,
              decoration: const InputDecoration(labelText: 'Teléfono (opcional)'),
              keyboardType: TextInputType.phone,
            ),
            if (_error != null) ...[const SizedBox(height: AgroEspacio.m), MensajeError(_error!)],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _crear, child: const Text('Crear')),
      ],
    );
  }
}
