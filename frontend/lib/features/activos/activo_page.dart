import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tarjeta_indicador.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../finanzas/imputacion.dart' show TarjetaGastosImputados;
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import 'activos_page.dart';
import 'alquiler_page.dart';
import 'modelos.dart';

/// Ficha de un activo: estado, servicio, consumo y bitácora.
class ActivoPage extends StatefulWidget {
  const ActivoPage({super.key, required this.sesion, required this.activoId});

  final Sesion sesion;
  final String activoId;

  @override
  State<ActivoPage> createState() => _ActivoPageState();
}

class _ActivoPageState extends State<ActivoPage> {
  late Future<ActivoDetalle> _carga = _cargar();
  late final Offline _offline = widget.sesion.offline;
  int _pendientes = 0;

  Future<ActivoDetalle> _cargar() async =>
      ActivoDetalle.desdeJson(await widget.sesion.api.leer('/api/activos/${widget.activoId}') as Map<String, dynamic>);

  @override
  void initState() {
    super.initState();
    _pendientes = _offline.deAnimal(widget.activoId).length;
    _offline.addListener(_alCambiarCola);
  }

  @override
  void dispose() {
    _offline.removeListener(_alCambiarCola);
    super.dispose();
  }

  void _alCambiarCola() {
    final n = _offline.deAnimal(widget.activoId).length;
    final bajo = n < _pendientes;
    _pendientes = n;
    if (!mounted) return;
    if (bajo) {
      _recargar();
    } else {
      setState(() {});
    }
  }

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

  void _mostrar(ActivoDetalle d) => setState(() {
        _carga = Future.value(d);
      });

  Future<void> _hoja(Widget hoja) async {
    final r = await showModalBottomSheet<ActivoDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => hoja,
    );
    if (r != null && mounted) _mostrar(r);
  }

  Future<void> _anular(ActivoDetalle d, RegistroActivo r) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Anular ${r.tipo.etiqueta.toLowerCase()}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formatearFecha(r.fecha)} · ${r.resumen(d.activo.medidor)}'),
            const SizedBox(height: AgroEspacio.m),
            TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (opcional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular')),
        ],
      ),
    );
    final texto = motivo.text.trim();
    motivo.dispose();
    if (ok != true || !mounted) return;
    try {
      final resp = await widget.sesion.api.enviarConCola(
        '/api/activos/registros/${r.id}/anular',
        {if (texto.isNotEmpty) 'motivo': texto},
        descripcion: 'Anulación · ${d.activo.nombre} · ${r.tipo.etiqueta}',
        animalId: d.activo.id,
      );
      if (!mounted) return;
      switch (resp) {
        case Enviado(:final respuesta):
          _mostrar(ActivoDetalle.desdeJson(respuesta as Map<String, dynamic>));
        case EnCola():
          avisarEnCola(context);
      }
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  /// Traslado a otra finca propia (asume conexión, como el alta de activos).
  /// Al terminar vuelve a la lista: el activo ya no es de esta finca.
  Future<void> _trasladar(ActivoDetalle d) async {
    final api = widget.sesion.api;
    List<Establecimiento> fincas;
    try {
      fincas = [
        for (final f in await api.get('/api/establecimientos') as List<dynamic>)
          if (Establecimiento.desdeJson(f as Map<String, dynamic>) case final e when e.id != d.activo.establecimientoId) e,
      ];
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
      return;
    }
    if (!mounted) return;
    final destino = await showDialog<Establecimiento>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Trasladar ${d.activo.nombre} a…'),
        children: [
          if (fincas.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AgroEspacio.l),
              child: Text('No hay otra finca a la que mover.'),
            ),
          for (final f in fincas)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, f), child: Text(f.nombre)),
        ],
      ),
    );
    if (destino == null || !mounted) return;
    try {
      await api.post('/api/activos/${d.activo.id}/traslado', {'establecimientoId': destino.id});
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${d.activo.nombre} pasó a ${destino.nombre}')));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  Future<void> _abrirAlquiler(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AlquilerPage(sesion: widget.sesion, alquilerId: id),
    ));
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final rol = widget.sesion.perfil!.rol;
    return FutureBuilder<ActivoDetalle>(
      future: _carga,
      builder: (context, snap) {
        final d = snap.data;
        return PantallaHierbas(
          titulo: d?.activo.nombre ?? 'Activo',
          subtitulo: d == null ? null : (d.activo.detalle.isEmpty ? d.activo.tipo.etiqueta : d.activo.detalle),
          acciones: [
            if (d != null && rol.gestionaEstablecimientos && d.activo.activo)
              IconButton(
                tooltip: 'Trasladar a otra finca',
                icon: const Icon(Icons.local_shipping_outlined),
                onPressed: () => _trasladar(d),
              ),
            if (d != null && rol.gestionaEstablecimientos)
              IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _hoja(ActivoSheet(api: widget.sesion.api, activo: d.activo)),
              ),
          ],
          botonFlotante: d != null && d.activo.activo && rol.puedeEscribir
              ? FloatingActionButton.extended(
                  onPressed: () => _hoja(RegistroActivoSheet(api: widget.sesion.api, activo: d.activo)),
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar'),
                )
              : null,
          cuerpo: switch (snap) {
            _ when snap.connectionState != ConnectionState.done => const Center(child: CircularProgressIndicator()),
            _ when snap.hasError => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudo cargar el activo',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]),
            _ => RefreshIndicator(
                onRefresh: _recargar,
                child: _Contenido(
                  d: d!,
                  pendientes: _offline.deAnimal(widget.activoId),
                  alAnular: rol.puedeEscribir ? (r) => _anular(d, r) : null,
                  alAbrirAlquiler: _abrirAlquiler,
                ),
              ),
          },
        );
      },
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({required this.d, required this.pendientes, required this.alAnular, required this.alAbrirAlquiler});

  final ActivoDetalle d;
  final List<Pendiente> pendientes;
  final ValueChanged<RegistroActivo>? alAnular;
  final ValueChanged<String> alAbrirAlquiler;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final a = d.activo;

    final tarjetas = <Widget>[
      if (a.conMedidor)
        TarjetaIndicador(
          etiqueta: a.medidor.etiqueta,
          valor: lecturaTexto(a.lecturaActual ?? a.lecturaInicial, a.medidor),
          nota: a.uso30 == null || a.uso30 == 0 ? 'Sin uso en 30 días' : '${lecturaTexto(a.uso30!, a.medidor)} en 30 días',
        ),
      TarjetaIndicador(
        etiqueta: 'Próximo servicio',
        valor: a.servicio == EstadoServicio.sinPlan ? '—' : a.servicio.etiqueta.replaceFirst('Servicio ', ''),
        nota: a.servicio == EstadoServicio.sinPlan ? 'Define cada cuánto en Editar' : a.proximoServicioTexto,
      ),
      TarjetaIndicador(
        etiqueta: 'Combustible',
        valor: '${formatearNumero(a.litros30, decimales: 0)} l',
        nota: a.consumo == null
            ? 'Cargado en 30 días'
            : '${formatearNumero(a.consumo!, decimales: 2)} l por ${a.medidor == Medidor.km ? 'km' : 'hora'}',
      ),
    ];

    final estado = switch (a) {
      _ when !a.activo => Etiqueta('Dado de baja', color: esquema.onSurfaceVariant),
      _ when a.estado == EstadoActivo.enReparacion =>
        Etiqueta('En reparación', icono: Icons.report_problem_outlined, color: esquema.error),
      _ => const Etiqueta('Operativo', icono: Icons.check_circle_outline),
    };

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
      children: [
        PanelVidrio(
          padding: const EdgeInsets.all(AgroEspacio.l - 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(a.tipo.icono, size: 32, color: esquema.primary),
              const SizedBox(width: AgroEspacio.m),
              Expanded(child: Text(a.tipo.etiqueta, style: t.titleMedium)),
              estado,
            ]),
            if (a.falla != null || a.fallaDesde != null) ...[
              const SizedBox(height: AgroEspacio.s),
              Text(
                'Falla desde el ${formatearFecha(a.fallaDesde!)}${a.falla == null ? '' : ': ${a.falla}'}',
                style: t.bodyMedium?.copyWith(color: esquema.error),
              ),
            ],
            const SizedBox(height: AgroEspacio.s),
            Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
              if (a.alquiladoA != null)
                Etiqueta(
                  'Alquilado a ${a.alquiladoA}${a.alquiladoHasta == null ? '' : ' hasta el ${formatearFecha(a.alquiladoHasta!)}'}',
                  icono: Icons.handshake_outlined,
                ),
              if (a.ultimoServicio != null)
                Etiqueta('Último servicio ${formatearFecha(a.ultimoServicio!)}', icono: Icons.build_outlined),
              if (a.valorUsd != null) Etiqueta('USD ${formatearMonto(a.valorUsd!)}', icono: Icons.sell_outlined),
              if (a.valorLibrosUsd != null)
                Etiqueta(
                  'En libros USD ${formatearMonto(a.valorLibrosUsd!)} · se deprecia '
                  'USD ${formatearMonto(a.depreciacionAnualUsd!)} al año',
                  icono: Icons.trending_down_rounded,
                  color: esquema.onSurfaceVariant,
                ),
            ]),
          ]),
        ),
        const SizedBox(height: AgroEspacio.m),
        FilaTarjetas(tarjetas: tarjetas, anchoMinimo: 640),
        if (d.alquileres.isNotEmpty) ...[
          const SizedBox(height: AgroEspacio.l),
          Text('Alquileres', style: t.titleMedium),
          const SizedBox(height: AgroEspacio.s),
          for (final x in d.alquileres) ...[
            FilaAlquiler(x, alTocar: () => alAbrirAlquiler(x.id)),
            const SizedBox(height: AgroEspacio.s),
          ],
        ],
        if (d.gastos != null) ...[
          const SizedBox(height: AgroEspacio.l),
          TarjetaGastosImputados(gastos: d.gastos!, nombre: 'esta máquina'),
        ],
        const SizedBox(height: AgroEspacio.l),
        Text('Bitácora', style: t.titleMedium),
        const SizedBox(height: AgroEspacio.s),
        for (final p in pendientes) ...[
          FilaTranslucida(
            child: ListTile(
              leading: Icon(p.rechazado ? Icons.error_outline : Icons.schedule_rounded,
                  color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
              title: Text(p.descripcion),
              subtitle: Text(p.rechazado ? 'Rechazado: ${p.error}' : 'Sin enviar: se envía al volver la señal'),
            ),
          ),
          const SizedBox(height: AgroEspacio.s),
        ],
        if (d.registros.isEmpty && pendientes.isEmpty)
          Text('Todavía no hay registros: anota las horas, el combustible y los servicios.',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
        for (final r in d.registros) ...[
          FilaTranslucida(
            child: ListTile(
              leading: Icon(r.tipo.icono,
                  color: r.anulado
                      ? esquema.onSurfaceVariant
                      : r.tipo == TipoRegistro.falla
                          ? esquema.error
                          : esquema.primary),
              title: Text(
                r.tipo.etiqueta,
                style: r.anulado ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
              ),
              subtitle: Text([
                formatearFecha(r.fecha),
                r.resumen(a.medidor),
                if (r.anulado) 'anulado',
              ].where((s) => s.isNotEmpty).join(' · ')),
              trailing: alAnular != null && !r.anulado && r.tipo != TipoRegistro.traslado
                  ? IconButton(
                      tooltip: 'Anular este registro',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: () => alAnular!(r),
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

/// Registro de bitácora. Devuelve la ficha recalculada, o null si se canceló o quedó en cola.
class RegistroActivoSheet extends StatefulWidget {
  const RegistroActivoSheet({super.key, required this.api, required this.activo});

  final ApiClient api;
  final Activo activo;

  @override
  State<RegistroActivoSheet> createState() => _RegistroActivoSheetState();
}

class _RegistroActivoSheetState extends State<RegistroActivoSheet> {
  final _form = GlobalKey<FormState>();
  final _lectura = TextEditingController();
  final _litros = TextEditingController();
  final _descripcion = TextEditingController();
  final String _id = uuidV4();

  late TipoRegistro _tipo =
      widget.activo.estado == EstadoActivo.enReparacion ? TipoRegistro.reparacion : TipoRegistro.uso;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  Activo get _a => widget.activo;

  @override
  void dispose() {
    for (final c in [_lectura, _litros, _descripcion]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final lectura = leerNumero(_lectura.text);
    final litros = leerNumero(_litros.text);
    final descripcion = _descripcion.text.trim();
    try {
      final r = await widget.api.enviarConCola(
        '/api/activos/${_a.id}/registros',
        {
          'id': _id,
          'tipo': _tipo.codigo,
          'fecha': instanteIso(_fecha),
          'lectura': ?lectura,
          if (_tipo == TipoRegistro.combustible) 'litros': ?litros,
          if (descripcion.isNotEmpty) 'descripcion': descripcion,
        },
        descripcion: [
          _tipo.etiqueta,
          _a.nombre,
          if (litros != null && _tipo == TipoRegistro.combustible) '${formatearNumero(litros)} l',
          if (lectura != null) lecturaTexto(lectura, _a.medidor),
        ].join(' · '),
        animalId: _a.id,
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(ActivoDetalle.desdeJson(respuesta as Map<String, dynamic>));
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final pistaDescripcion = switch (_tipo) {
      TipoRegistro.uso => 'Ej. rastra en el potrero 3',
      TipoRegistro.combustible => 'Ej. gasoil, bombona de 200 l',
      TipoRegistro.mantenimiento => 'Ej. cambio de aceite y filtros',
      TipoRegistro.falla => 'Ej. pierde aceite, no arranca',
      TipoRegistro.reparacion => 'Ej. cambio de retenes',
      TipoRegistro.traslado => '',
    };
    final descripcionRequerida = _tipo == TipoRegistro.falla;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar', style: t.headlineSmall),
              Text(
                [_a.nombre, if (_a.lecturaActual != null) lecturaTexto(_a.lecturaActual!, _a.medidor)].join(' · '),
                style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AgroEspacio.l),
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                for (final tipo in TipoRegistro.values.where((t) => t.usuario))
                  ChoiceChip(
                    avatar: Icon(tipo.icono, size: 18),
                    label: Text(tipo.etiqueta),
                    selected: _tipo == tipo,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _tipo = tipo;
                      _error = null;
                    }),
                  ),
              ]),
              const SizedBox(height: AgroEspacio.l),
              CampoFecha(etiqueta: 'Fecha', valor: _fecha, alCambiar: (d) => setState(() => _fecha = d ?? _fecha)),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_tipo == TipoRegistro.combustible) ...[
                  Expanded(
                    child: TextFormField(
                      controller: _litros,
                      decoration: const InputDecoration(labelText: 'Litros', suffixText: 'l'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        final n = leerNumero(v ?? '');
                        return (n == null || n <= 0 || n > 100000) ? 'Indica los litros' : null;
                      },
                    ),
                  ),
                  if (_a.conMedidor) const SizedBox(width: AgroEspacio.m),
                ],
                if (_a.conMedidor)
                  Expanded(
                    child: TextFormField(
                      controller: _lectura,
                      decoration: InputDecoration(
                        labelText: _tipo == TipoRegistro.uso ? _a.medidor.etiqueta : '${_a.medidor.etiqueta} (opcional)',
                        suffixText: _a.medidor.unidad,
                        helperText: _tipo == TipoRegistro.uso ? 'Lo que marca al terminar' : null,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return _tipo == TipoRegistro.uso ? 'Indica la lectura' : null;
                        }
                        final n = leerNumero(v);
                        if (n == null || n < 0) return 'No válida';
                        final actual = _a.lecturaActual;
                        return actual != null && n < actual && DateUtils.isSameDay(_fecha, DateTime.now())
                            ? 'Es menor que la última (${formatearNumero(actual)})'
                            : null;
                      },
                    ),
                  ),
              ]),
              sep,
              TextFormField(
                controller: _descripcion,
                decoration: InputDecoration(
                  labelText: descripcionRequerida ? '¿Qué falla?' : 'Detalle (opcional)',
                  hintText: pistaDescripcion,
                ),
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                validator: (v) => descripcionRequerida && (v?.trim().isEmpty ?? true) ? 'Describe la falla' : null,
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}
