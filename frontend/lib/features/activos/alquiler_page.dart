import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tarjeta_indicador.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../finanzas/modelos.dart' show Contacto;
import '../finanzas/nuevo_gasto_sheet.dart' show fechaIsoGasto;
import '../potreros/modelos.dart' show PanelPastoreo, Potrero;
import 'modelos.dart';

/// Detalle de un alquiler: lo devengado, lo pagado, el saldo y los movimientos.
/// Es de gestión (ADMIN/GERENTE) y asume conexión, como finanzas.
class AlquilerPage extends StatefulWidget {
  const AlquilerPage({super.key, required this.sesion, required this.alquilerId});

  final Sesion sesion;
  final String alquilerId;

  @override
  State<AlquilerPage> createState() => _AlquilerPageState();
}

class _AlquilerPageState extends State<AlquilerPage> {
  late Future<AlquilerDetalle> _carga = _cargar();

  ApiClient get _api => widget.sesion.api;

  Future<AlquilerDetalle> _cargar() async =>
      AlquilerDetalle.desdeJson(await _api.get('/api/alquileres/${widget.alquilerId}') as Map<String, dynamic>);

  Future<void> _recargar() async {
    final f = _cargar();
    setState(() {
      _carga = f;
    });
    try {
      await f;
    } catch (_) {
      // El error lo muestra el FutureBuilder.
    }
  }

  void _mostrar(AlquilerDetalle d) => setState(() {
        _carga = Future.value(d);
      });

  Future<void> _ejecutar(Future<dynamic> Function() accion) async {
    try {
      _mostrar(AlquilerDetalle.desdeJson(await accion() as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  Future<void> _movimiento(Alquiler a, {required bool pago}) async {
    final r = await showModalBottomSheet<AlquilerDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => MovimientoAlquilerSheet(api: _api, alquiler: a, pago: pago),
    );
    if (r != null && mounted) _mostrar(r);
  }

  Future<void> _terminar(Alquiler a) async {
    final hoy = DateTime.now();
    final fin = await showDatePicker(
      context: context,
      initialDate: a.fin ?? (hoy.isBefore(a.inicio) ? a.inicio : hoy),
      firstDate: a.inicio,
      lastDate: DateTime(hoy.year + 5),
      helpText: 'Último día del alquiler',
    );
    if (fin == null || !mounted) return;
    await _ejecutar(() => _api.put('/api/alquileres/${a.id}/fin', {'fin': fechaIsoGasto(fin)}));
  }

  Future<String?> _pedirMotivo(String titulo, String detalle) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(detalle),
          const SizedBox(height: AgroEspacio.m),
          TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (opcional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular')),
        ],
      ),
    );
    final texto = motivo.text.trim();
    motivo.dispose();
    return ok == true ? texto : null;
  }

  Future<void> _anular(Alquiler a) async {
    final motivo = await _pedirMotivo('¿Anular el alquiler?', '${a.descripcion} · ${a.contraparte}');
    if (motivo == null || !mounted) return;
    await _ejecutar(() => _api.post('/api/alquileres/${a.id}/anular', {if (motivo.isNotEmpty) 'motivo': motivo}));
  }

  Future<void> _anularMovimiento(MovimientoAlquiler m) async {
    final motivo = await _pedirMotivo(
        m.pago ? '¿Anular el pago?' : '¿Anular el cargo?', '${formatearFecha(m.fecha)} · USD ${formatearMonto(m.montoUsd)}');
    if (motivo == null || !mounted) return;
    await _ejecutar(
        () => _api.post('/api/alquileres/movimientos/${m.id}/anular', {if (motivo.isNotEmpty) 'motivo': motivo}));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AlquilerDetalle>(
      future: _carga,
      builder: (context, snap) {
        final d = snap.data;
        final a = d?.alquiler;
        final abierto = a != null && a.estado != EstadoAlquiler.anulado;
        return PantallaHierbas(
          titulo: a?.descripcion ?? 'Alquiler',
          subtitulo: a == null ? null : '${a.sentido.etiqueta} · ${a.contraparte}',
          acciones: [
            if (abierto)
              PopupMenuButton<String>(
                tooltip: 'Más opciones',
                onSelected: (v) => v == 'fin' ? _terminar(a) : _anular(a),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'fin', child: Text(a.fin == null ? 'Terminar' : 'Cambiar el fin')),
                  const PopupMenuItem(value: 'anular', child: Text('Anular alquiler')),
                ],
              ),
          ],
          botonFlotante: abierto
              ? FloatingActionButton.extended(
                  onPressed: () => _movimiento(a, pago: true),
                  icon: const Icon(Icons.payments_outlined),
                  label: Text(a.sentido == Sentido.dado ? 'Registrar cobro' : 'Registrar pago'),
                )
              : null,
          cuerpo: switch (snap) {
            _ when snap.connectionState != ConnectionState.done => const Center(child: CircularProgressIndicator()),
            _ when snap.hasError => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudo cargar el alquiler',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]),
            _ => RefreshIndicator(
                onRefresh: _recargar,
                child: _contenido(context, d!, abierto),
              ),
          },
        );
      },
    );
  }

  Widget _contenido(BuildContext context, AlquilerDetalle d, bool abierto) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final a = d.alquiler;
    final devengadoNota = switch (a.modalidad) {
      Modalidad.dia => '${a.periodos ?? 0} días',
      Modalidad.mes => '${a.periodos ?? 0} ${a.periodos == 1 ? 'mes iniciado' : 'meses iniciados'}',
      Modalidad.fijo => 'Monto fijo',
      _ => 'Según el trabajo cargado',
    };
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
      children: [
        PanelVidrio(
          padding: const EdgeInsets.all(AgroEspacio.l - 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(a.objeto.icono, size: 32, color: esquema.primary),
              const SizedBox(width: AgroEspacio.m),
              Expanded(child: Text(a.tarifaTexto, style: t.titleMedium)),
              Etiqueta(a.estado.etiqueta,
                  color: a.estado == EstadoAlquiler.vigente ? null : esquema.onSurfaceVariant),
            ]),
            const SizedBox(height: AgroEspacio.s),
            Text(
              [a.objeto.etiqueta, if (a.bien != null) a.bien!, a.vigencia].join(' · '),
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
            ),
            if (a.motivoAnulacion != null || a.observacion != null) ...[
              const SizedBox(height: AgroEspacio.s),
              Text(a.motivoAnulacion ?? a.observacion!, style: t.bodySmall),
            ],
          ]),
        ),
        const SizedBox(height: AgroEspacio.m),
        FilaTarjetas(anchoMinimo: 640, tarjetas: [
          TarjetaIndicador(etiqueta: 'Devengado', valor: 'USD ${formatearMonto(a.devengadoUsd)}', nota: devengadoNota),
          TarjetaIndicador(
            etiqueta: a.sentido == Sentido.dado ? 'Cobrado' : 'Pagado',
            valor: 'USD ${formatearMonto(a.pagadoUsd)}',
          ),
          TarjetaIndicador(
            etiqueta: a.saldoUsd < 0 ? 'Adelantado' : a.sentido.saldo,
            valor: 'USD ${formatearMonto(a.saldoUsd.abs())}',
          ),
        ]),
        if (abierto && a.modalidad.porTrabajo) ...[
          const SizedBox(height: AgroEspacio.m),
          OutlinedButton.icon(
            onPressed: () => _movimiento(a, pago: false),
            icon: const Icon(Icons.add),
            label: Text(a.modalidad == Modalidad.hora ? 'Cargar horas trabajadas' : 'Cargar hectáreas trabajadas'),
          ),
        ] else if (abierto) ...[
          const SizedBox(height: AgroEspacio.s),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _movimiento(a, pago: false),
              icon: const Icon(Icons.add),
              label: const Text('Cargo extra'),
            ),
          ),
        ],
        const SizedBox(height: AgroEspacio.l),
        Text('Movimientos', style: t.titleMedium),
        const SizedBox(height: AgroEspacio.s),
        if (d.movimientos.isEmpty)
          Text('Sin cargos ni pagos registrados.', style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
        for (final m in d.movimientos) ...[
          FilaTranslucida(
            child: ListTile(
              leading: Icon(m.pago ? Icons.payments_outlined : Icons.receipt_long_outlined,
                  color: m.anulado ? esquema.onSurfaceVariant : esquema.primary),
              title: Text(
                '${m.pago ? (a.sentido == Sentido.dado ? 'Cobro' : 'Pago') : 'Cargo'} · USD ${formatearMonto(m.montoUsd)}',
                style: m.anulado ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
              ),
              subtitle: Text([
                formatearFecha(m.fecha),
                if (m.cantidad != null) '${formatearNumero(m.cantidad!)} ${a.modalidad.unidad}',
                ?m.referencia,
                ?m.observacion,
                if (m.anulado) 'anulado',
              ].join(' · ')),
              trailing: abierto && !m.anulado
                  ? IconButton(
                      tooltip: 'Anular',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: () => _anularMovimiento(m),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: AgroEspacio.s),
        ],
      ],
    );
  }
}

/// Cargo (horas, hectáreas o extra) o pago de un alquiler.
class MovimientoAlquilerSheet extends StatefulWidget {
  const MovimientoAlquilerSheet({super.key, required this.api, required this.alquiler, required this.pago});

  final ApiClient api;
  final Alquiler alquiler;
  final bool pago;

  @override
  State<MovimientoAlquilerSheet> createState() => _MovimientoAlquilerSheetState();
}

class _MovimientoAlquilerSheetState extends State<MovimientoAlquilerSheet> {
  final _form = GlobalKey<FormState>();
  late final _monto = TextEditingController(
      text: widget.pago && widget.alquiler.saldoUsd > 0 ? formatearNumero(widget.alquiler.saldoUsd, decimales: 2) : '');
  final _cantidad = TextEditingController();
  final _referencia = TextEditingController();
  final String _id = uuidV4();
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  Alquiler get _a => widget.alquiler;
  bool get _porTrabajo => !widget.pago && _a.modalidad.porTrabajo;

  @override
  void initState() {
    super.initState();
    _cantidad.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_monto, _cantidad, _referencia]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/api/alquileres/${_a.id}/movimientos', {
        'id': _id,
        'tipo': widget.pago ? 'PAGO' : 'CARGO',
        'fecha': fechaIsoGasto(_fecha),
        if (_porTrabajo) 'cantidad': leerNumero(_cantidad.text) else 'montoUsd': leerNumero(_monto.text),
        if (_referencia.text.trim().isNotEmpty) 'referencia': _referencia.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(AlquilerDetalle.desdeJson(r as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  String? _positivo(String? v) {
    final n = leerNumero(v ?? '');
    return (n == null || n <= 0) ? 'Requerido' : null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final titulo = widget.pago
        ? (_a.sentido == Sentido.dado ? 'Registrar cobro' : 'Registrar pago')
        : _porTrabajo
            ? 'Cargar trabajo'
            : 'Cargo extra';
    final cantidad = leerNumero(_cantidad.text);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(titulo, style: t.headlineSmall),
            Text('${_a.descripcion} · ${_a.contraparte}',
                style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.l),
            CampoFecha(etiqueta: 'Fecha', valor: _fecha, alCambiar: (d) => setState(() => _fecha = d ?? _fecha)),
            sep,
            if (_porTrabajo)
              TextFormField(
                controller: _cantidad,
                decoration: InputDecoration(
                  labelText: _a.modalidad == Modalidad.hora ? 'Horas trabajadas' : 'Hectáreas trabajadas',
                  suffixText: _a.modalidad.unidad,
                  helperText: cantidad == null ? _a.tarifaTexto : '= USD ${formatearMonto(cantidad * _a.tarifaUsd)}',
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: _positivo,
              )
            else
              TextFormField(
                controller: _monto,
                decoration: const InputDecoration(labelText: 'Monto', prefixText: 'USD '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: _positivo,
              ),
            sep,
            TextFormField(
              controller: _referencia,
              decoration: InputDecoration(
                labelText: widget.pago ? 'Referencia (opcional)' : 'Concepto (opcional)',
                hintText: widget.pago ? 'Ej. Zelle 0012, efectivo' : 'Ej. gasoil del operador',
              ),
            ),
            if (_error != null) ...[sep, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
          ]),
        ),
      ),
    );
  }
}

/// Alta de un alquiler. Devuelve el detalle creado, o null si se canceló.
class NuevoAlquilerSheet extends StatefulWidget {
  const NuevoAlquilerSheet({super.key, required this.api, required this.establecimientoId});

  final ApiClient api;
  final String establecimientoId;

  @override
  State<NuevoAlquilerSheet> createState() => _NuevoAlquilerSheetState();
}

class _NuevoAlquilerSheetState extends State<NuevoAlquilerSheet> {
  final _form = GlobalKey<FormState>();
  final _descripcion = TextEditingController();
  final _tarifa = TextEditingController();
  final _cantidad = TextEditingController();
  final String _id = uuidV4();

  Sentido _sentido = Sentido.dado;
  ObjetoAlquiler _objeto = ObjetoAlquiler.maquinaria;
  Modalidad _modalidad = Modalidad.hora;
  DateTime _inicio = DateTime.now();
  DateTime? _fin;
  List<Contacto>? _contactos;
  List<Activo> _activos = const [];
  List<Potrero> _potreros = const [];
  String? _contactoId;
  String? _bienId;
  bool _enviando = false;
  String? _error;

  /// Activo o potrero propio que se alquila (solo cuando la finca lo da).
  bool get _conActivo =>
      _sentido == Sentido.dado && (_objeto == ObjetoAlquiler.maquinaria || _objeto == ObjetoAlquiler.instalacion);
  bool get _conPotrero =>
      _sentido == Sentido.dado &&
      (_objeto == ObjetoAlquiler.potrero || _objeto == ObjetoAlquiler.pastaje || _objeto == ObjetoAlquiler.tierra);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in [_descripcion, _tarifa, _cantidad]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    final base = '/api/establecimientos/${widget.establecimientoId}';
    try {
      final r = await Future.wait([
        widget.api.get('/api/contactos'),
        widget.api.leer('$base/activos'),
        widget.api.leer('$base/pastoreo'),
      ]);
      if (!mounted) return;
      setState(() {
        _contactos = [for (final c in r[0] as List<dynamic>) Contacto.desdeJson(c as Map<String, dynamic>)];
        _activos = PanelActivos.desdeJson(r[1] as Map<String, dynamic>).activos.where((a) => a.activo).toList();
        _potreros = PanelPastoreo.desdeJson(r[2] as Map<String, dynamic>).activos;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  void _elegirObjeto(ObjetoAlquiler o) => setState(() {
        _objeto = o;
        _bienId = null;
        _modalidad = o == ObjetoAlquiler.maquinaria ? Modalidad.hora : Modalidad.mes;
      });

  Future<void> _nuevoContacto() async {
    final c = await showDialog<Contacto>(context: context, builder: (_) => _DialogoContacto(api: widget.api));
    if (c == null || !mounted) return;
    setState(() {
      _contactos = [...?_contactos, c]..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
      _contactoId = c.id;
    });
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_contactoId == null) {
      setState(() => _error = 'Elige con quién es el alquiler');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/api/establecimientos/${widget.establecimientoId}/alquileres', {
        'id': _id,
        'sentido': _sentido.codigo,
        'objeto': _objeto.codigo,
        if (_conActivo) 'activoId': ?_bienId,
        if (_conPotrero) 'potreroId': ?_bienId,
        'contactoId': _contactoId,
        'descripcion': _descripcion.text.trim(),
        'modalidad': _modalidad.codigo,
        'tarifaUsd': leerNumero(_tarifa.text),
        if (!_modalidad.porTrabajo) 'cantidad': ?leerNumero(_cantidad.text),
        'inicio': fechaIsoGasto(_inicio),
        if (_fin != null) 'fin': fechaIsoGasto(_fin!),
      });
      if (mounted) Navigator.of(context).pop(AlquilerDetalle.desdeJson(r as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final etiquetaCantidad = switch (_objeto) {
      ObjetoAlquiler.pastaje => 'Cabezas',
      ObjetoAlquiler.potrero || ObjetoAlquiler.tierra => 'Hectáreas',
      _ => 'Unidades',
    };
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Nuevo alquiler', style: t.headlineSmall),
            const SizedBox(height: AgroEspacio.l),
            SegmentedButton<Sentido>(
              segments: [for (final s in Sentido.values) ButtonSegment(value: s, label: Text(s.etiqueta))],
              selected: {_sentido},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _sentido = s.first;
                _bienId = null;
              }),
            ),
            sep,
            Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
              for (final o in ObjetoAlquiler.values)
                if (o != ObjetoAlquiler.pastaje || _sentido == Sentido.dado)
                  ChoiceChip(
                    avatar: Icon(o.icono, size: 18),
                    label: Text(o.etiqueta),
                    selected: _objeto == o,
                    showCheckmark: false,
                    onSelected: (_) => _elegirObjeto(o),
                  ),
            ]),
            if (_objeto == ObjetoAlquiler.pastaje) ...[
              const SizedBox(height: AgroEspacio.s),
              Text('Ganado ajeno que pasta en tus potreros, cobrado por cabeza.',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
            sep,
            if (_contactos == null && _error == null)
              const LinearProgressIndicator()
            else
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _contactoId,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: _sentido == Sentido.dado ? 'Se lo alquilo a' : 'Me lo alquila'),
                    items: [
                      for (final c in _contactos ?? const <Contacto>[])
                        DropdownMenuItem(value: c.id, child: Text(c.titulo, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _contactoId = v),
                  ),
                ),
                const SizedBox(width: AgroEspacio.s),
                IconButton.filledTonal(
                  tooltip: 'Nuevo contacto',
                  onPressed: _nuevoContacto,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                ),
              ]),
            if (_conActivo && _activos.isNotEmpty) ...[
              sep,
              DropdownButtonFormField<String?>(
                initialValue: _bienId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Activo propio (opcional)'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Ninguno en particular')),
                  for (final a in _activos) DropdownMenuItem<String?>(value: a.id, child: Text(a.nombre)),
                ],
                onChanged: (v) => setState(() {
                  _bienId = v;
                  final elegido = _activos.where((a) => a.id == v).firstOrNull;
                  if (elegido != null && _descripcion.text.trim().isEmpty) _descripcion.text = elegido.nombre;
                }),
              ),
            ],
            if (_conPotrero && _potreros.isNotEmpty) ...[
              sep,
              DropdownButtonFormField<String?>(
                initialValue: _bienId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Potrero (opcional)'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Ninguno en particular')),
                  for (final p in _potreros) DropdownMenuItem<String?>(value: p.id, child: Text(p.nombre)),
                ],
                onChanged: (v) => setState(() => _bienId = v),
              ),
            ],
            sep,
            TextFormField(
              controller: _descripcion,
              decoration: InputDecoration(
                labelText: 'Descripción',
                hintText: _objeto == ObjetoAlquiler.pastaje ? 'Ej. Novillos de El Vecino' : 'Ej. Tractor con operador',
              ),
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
            ),
            sep,
            Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
              for (final m in Modalidad.values)
                ChoiceChip(
                  label: Text(m.etiqueta),
                  selected: _modalidad == m,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _modalidad = m),
                ),
            ]),
            sep,
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextFormField(
                  controller: _tarifa,
                  decoration: InputDecoration(
                    labelText: _modalidad == Modalidad.fijo ? 'Monto' : 'Tarifa',
                    prefixText: 'USD ',
                    suffixText: _modalidad.unidad.isEmpty ? null : 'por ${_modalidad.unidad}',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    final n = leerNumero(v ?? '');
                    return (n == null || n < 0) ? 'Requerido' : null;
                  },
                ),
              ),
              if (!_modalidad.porTrabajo && _modalidad != Modalidad.fijo) ...[
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _cantidad,
                    decoration: InputDecoration(labelText: '$etiquetaCantidad (opcional)', helperText: 'Multiplica la tarifa'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return (n == null || n <= 0) ? 'No válida' : null;
                    },
                  ),
                ),
              ],
            ]),
            if (_modalidad.porTrabajo) ...[
              const SizedBox(height: AgroEspacio.s),
              Text('Las horas o hectáreas se cargan a medida que se trabajan.',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
            sep,
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: CampoFecha(
                  etiqueta: 'Inicio',
                  valor: _inicio,
                  ultima: DateTime(DateTime.now().year + 2),
                  alCambiar: (d) => setState(() => _inicio = d ?? _inicio),
                ),
              ),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: CampoFecha(
                  etiqueta: 'Fin (opcional)',
                  valor: _fin,
                  primera: _inicio,
                  ultima: DateTime(DateTime.now().year + 5),
                  opcional: true,
                  alCambiar: (d) => setState(() => _fin = d),
                ),
              ),
            ]),
            if (_error != null) ...[sep, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            BotonPrincipal(texto: 'Registrar alquiler', cargando: _enviando, alPresionar: _guardar),
          ]),
        ),
      ),
    );
  }
}

class _DialogoContacto extends StatefulWidget {
  const _DialogoContacto({required this.api});

  final ApiClient api;

  @override
  State<_DialogoContacto> createState() => _DialogoContactoState();
}

class _DialogoContactoState extends State<_DialogoContacto> {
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
        'tipo': 'AMBOS',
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
      title: const Text('Nuevo contacto'),
      content: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            controller: _nombre,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Hacienda El Vecino'),
            textCapitalization: TextCapitalization.words,
            validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
          ),
          const SizedBox(height: AgroEspacio.m),
          TextFormField(
            controller: _rif,
            decoration: const InputDecoration(labelText: 'RIF o cédula (opcional)', hintText: 'J-12345678-9'),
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
        ]),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _crear, child: const Text('Crear')),
      ],
    );
  }
}
