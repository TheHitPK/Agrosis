import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tarjeta_indicador.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../economia/panel_economia.dart' show PanelEconomiaLote;
import '../finanzas/imputacion.dart' show TarjetaGastosImputados;
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import '../sanidad/guias.dart';
import '../sanidad/modelos.dart' show Producto;
import 'modelos.dart';
import 'division_lote_page.dart';
import 'incubacion_sheet.dart';
import 'traslado_lote_page.dart';

/// Ficha de un lote: existencias, indicadores e historial.
class LotePage extends StatefulWidget {
  const LotePage({super.key, required this.sesion, required this.loteId});

  final Sesion sesion;
  final String loteId;

  @override
  State<LotePage> createState() => _LotePageState();
}

class _LotePageState extends State<LotePage> {
  late Future<LoteDetalle> _carga = _cargar();
  late final Offline _offline = widget.sesion.offline;
  int _pendientes = 0;

  Future<LoteDetalle> _cargar() async =>
      LoteDetalle.desdeJson(await widget.sesion.api.leer('/api/lotes/${widget.loteId}') as Map<String, dynamic>);

  @override
  void initState() {
    super.initState();
    _pendientes = _offline.deAnimal(widget.loteId).length;
    _offline.addListener(_alCambiarCola);
  }

  @override
  void dispose() {
    _offline.removeListener(_alCambiarCola);
    super.dispose();
  }

  /// Cuando se envía un registro pendiente de este lote, se recarga la ficha.
  void _alCambiarCola() {
    final n = _offline.deAnimal(widget.loteId).length;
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

  Future<void> _registrar(LoteDetalle d) async {
    final r = await showModalBottomSheet<LoteDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => RegistroLoteSheet(
          api: widget.sesion.api, lote: d.lote, huevosEnExistencia: d.indicadores.huevosEnExistencia),
    );
    if (r == null || !mounted) return;
    setState(() {
      _carga = Future.value(r);
    });
  }

  Future<void> _hoja(Widget hoja) async {
    final r = await showModalBottomSheet<LoteDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => hoja,
    );
    if (r == null || !mounted) return;
    setState(() {
      _carga = Future.value(r);
    });
  }

  Future<void> _trasladar(Lote l) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TrasladoLotePage(api: widget.sesion.api, lote: l),
    ));
    if (ok != true || !mounted) return;
    // Ya no es de esta finca: se vuelve a la lista, que se recarga.
    final mensajero = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    mensajero.showSnackBar(SnackBar(content: Text('${l.codigo} trasladado')));
  }

  Future<void> _partir(Lote l) async {
    final aviso = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => DivisionLotePage(api: widget.sesion.api, lote: l),
    ));
    if (aviso == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso)));
    _recargar();
  }

  Future<void> _anular(LoteDetalle d, EventoLote e) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Anular ${e.tipo.etiqueta.toLowerCase()}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formatearFecha(e.fecha)} · ${e.resumen(d.lote.especieId)}'),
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
      final r = await widget.sesion.api.enviarConCola(
        '/api/lotes/${d.lote.id}/eventos',
        {
          'id': uuidV4(),
          'tipo': 'ANULACION',
          'datos': {'eventoId': e.id, if (texto.isNotEmpty) 'motivo': texto},
        },
        descripcion: 'Anulación · ${d.lote.codigo} · ${e.tipo.etiqueta}',
        animalId: d.lote.id,
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          setState(() {
            _carga = Future.value(LoteDetalle.desdeJson(respuesta as Map<String, dynamic>));
          });
        case EnCola():
          avisarEnCola(context);
      }
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    return FutureBuilder<LoteDetalle>(
      future: _carga,
      builder: (context, snap) {
        final d = snap.data;
        return PantallaHierbas(
          titulo: d?.lote.codigo ?? 'Lote',
          subtitulo: d?.lote.detalle,
          acciones: [
            if (d != null && d.lote.activo && puedeEscribir && d.lote.cantidadActual > 1)
              IconButton(
                tooltip: 'Partir el lote',
                icon: const Icon(Icons.call_split_rounded),
                onPressed: () => _partir(d.lote),
              ),
            if (d != null && d.lote.activo && puedeEscribir)
              IconButton(
                tooltip: 'Trasladar a otra finca',
                icon: const Icon(Icons.local_shipping_outlined),
                onPressed: () => _trasladar(d.lote),
              ),
          ],
          // Cerrado el lote, todavía se venden los huevos que quedaron.
          botonFlotante: d != null && (d.lote.activo || d.indicadores.huevosEnExistencia > 0) && puedeEscribir
              ? FloatingActionButton.extended(
                  onPressed: () => _registrar(d),
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar'),
                )
              : null,
          cuerpo: switch (snap) {
            _ when snap.connectionState != ConnectionState.done => const Center(child: CircularProgressIndicator()),
            _ when snap.hasError => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudo cargar el lote',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]),
            _ => RefreshIndicator(
                onRefresh: _recargar,
                child: _Contenido(
                  d: d!,
                  pendientes: _offline.deAnimal(widget.loteId),
                  alAnular: puedeEscribir ? (e) => _anular(d, e) : null,
                  alIncubar: puedeEscribir && d.lote.activo
                      ? () => _hoja(IncubarSheet(
                          api: widget.sesion.api, lote: d.lote, apartados: d.indicadores.huevosIncubables))
                      : null,
                  alNacer: puedeEscribir
                      ? (inc) => _hoja(NacimientoSheet(api: widget.sesion.api, lote: d.lote, incubacion: inc))
                      : null,
                ),
              ),
          },
        );
      },
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({
    required this.d,
    required this.pendientes,
    required this.alAnular,
    this.alIncubar,
    this.alNacer,
  });

  final LoteDetalle d;
  final List<Pendiente> pendientes;
  final ValueChanged<EventoLote>? alAnular;
  final VoidCallback? alIncubar;
  final ValueChanged<Incubacion>? alNacer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final l = d.lote;
    final i = d.indicadores;
    final postura = l.proposito.ponedor;

    final tarjetas = <Widget>[
      TarjetaIndicador(
        etiqueta: 'Mortalidad',
        valor: '${formatearNumero(i.mortalidadPct ?? 0)} %',
        nota: '${formatearEntero(l.muertes)} de ${formatearEntero(l.cantidadInicial)}',
      ),
      if (i.machos != null)
        TarjetaIndicador(
          etiqueta: 'Gallos',
          valor: formatearEntero(i.machos!),
          nota: i.machos! > 0
              ? '${formatearEntero(i.hembras ?? 0)} hembras · 1 por '
                  '${formatearNumero((i.hembras ?? 0) / i.machos!, decimales: 0)}'
              : 'Sin gallos no hay huevo fértil',
        ),
      if (postura) ...[
        TarjetaIndicador(
          etiqueta: 'Postura',
          valor: i.posturaPct == null ? '—' : '${formatearNumero(i.posturaPct!)} %',
          nota: i.huevos7Dias == null ? null : '${formatearEntero(i.huevos7Dias!)} huevos en 7 días',
        ),
      ] else ...[
        TarjetaIndicador(
          etiqueta: 'Peso promedio',
          valor: l.pesoPromedioKg == null ? '—' : formatearKg(l.pesoPromedioKg!),
          nota: i.gananciaDiariaG == null ? 'Registra una pesada' : 'Gana ${formatearNumero(i.gananciaDiariaG!)} g/día',
        ),
        TarjetaIndicador(
          etiqueta: 'Conversión',
          valor: i.conversion == null ? '—' : formatearNumero(i.conversion!, decimales: 2),
          nota: i.conversion == null ? 'Con alimento y pesadas' : 'kg de alimento por kg ganado',
        ),
      ],
      TarjetaIndicador(
        etiqueta: 'Alimento',
        valor: '${formatearNumero(i.alimentoKg, decimales: 0)} kg',
        nota: i.consumoGDia == null
            ? 'Total consumido'
            : '${formatearNumero(i.consumoGDia!, decimales: 0)} g por ${nombreAnimales(l.especieId, cantidad: 1)} al día',
      ),
    ];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
      children: [
        PanelVidrio(
          padding: const EdgeInsets.all(AgroEspacio.l - 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatearEntero(l.cantidadActual),
                      style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, height: 1)),
                  const SizedBox(width: AgroEspacio.s),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(l.animales, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
                  ),
                  const Spacer(),
                  if (!l.activo) Etiqueta('Cerrado', color: esquema.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: AgroEspacio.s),
              Text(
                [
                  'Edad ${formatearEdadDias(l.edadDias)}',
                  'ingresó el ${formatearFecha(l.fechaIngreso)}',
                  if (l.fechaCierre != null) 'cerró el ${formatearFecha(l.fechaCierre!)}',
                ].join(' · '),
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
              ),
              if (i.vendidos > 0 || i.descartes > 0 || i.huevosTotal > 0 || i.separados > 0) ...[
                const SizedBox(height: AgroEspacio.s),
                Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                  if (i.vendidos > 0)
                    Etiqueta('${formatearEntero(i.vendidos)} vendidos'
                        '${i.kgVendidos > 0 ? ' · ${formatearNumero(i.kgVendidos, decimales: 0)} kg' : ''}'),
                  if (i.descartes > 0) Etiqueta('${formatearEntero(i.descartes)} descartados'),
                  if (i.separados > 0)
                    Etiqueta('${formatearEntero(i.separados)} a otro lote', icono: Icons.call_split_rounded),
                  if (i.huevosTotal > 0) Etiqueta('${formatearEntero(i.huevosTotal)} huevos', icono: Icons.egg_outlined),
                  if (i.huevosVendidos > 0) Etiqueta('${formatearEntero(i.huevosVendidos)} huevos vendidos'),
                  if (i.huevosEnExistencia > 0) Etiqueta('${formatearEntero(i.huevosEnExistencia)} sin vender'),
                  if (i.huevosEnRetiro > 0)
                    Etiqueta('${formatearEntero(i.huevosEnRetiro)} de retiro (descartados)',
                        color: esquema.onSurfaceVariant),
                ]),
              ],
              if (l.enRetiro) ...[
                const SizedBox(height: AgroEspacio.s),
                Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                  if (l.retiroCarneHasta != null)
                    Etiqueta('En retiro de carne hasta el ${formatearFecha(l.retiroCarneHasta!)}',
                        icono: Icons.block_rounded, color: esquema.error),
                  if (l.retiroHuevoHasta != null)
                    Etiqueta('Huevos en retiro hasta el ${formatearFecha(l.retiroHuevoHasta!)}',
                        icono: Icons.block_rounded, color: esquema.error),
                ]),
              ],
            ],
          ),
        ),
        const SizedBox(height: AgroEspacio.m),
        FilaTarjetas(tarjetas: tarjetas, anchoMinimo: 720),
        if (esAve(l.especieId) && (l.proposito.conGallos || d.incubaciones.isNotEmpty)) ...[
          const SizedBox(height: AgroEspacio.l),
          _PanelIncubaciones(d: d, alIncubar: alIncubar, alNacer: alNacer),
        ],
        if (d.economia != null) ...[
          const SizedBox(height: AgroEspacio.l),
          PanelEconomiaLote(e: d.economia!, cerrado: !l.activo),
        ],
        if (d.gastos != null) ...[
          const SizedBox(height: AgroEspacio.l),
          TarjetaGastosImputados(gastos: d.gastos!, nombre: 'este lote'),
        ],
        const SizedBox(height: AgroEspacio.l),
        Text('Historial', style: t.titleMedium),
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
        for (final e in d.eventos.where((e) => e.tipo != TipoEventoLote.anulacion)) ...[
          FilaTranslucida(
            child: ListTile(
              leading: Icon(e.tipo.icono, color: e.anulado ? esquema.onSurfaceVariant : esquema.primary),
              title: Text(
                e.tipo.etiqueta,
                style: e.anulado ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
              ),
              subtitle: Text([
                formatearFecha(e.fecha),
                e.resumen(l.especieId),
                if (e.anulado) 'anulado',
                ?e.observacion,
              ].where((s) => s.isNotEmpty).join(' · ')),
              trailing: alAnular != null && !e.anulado && e.tipo != TipoEventoLote.ingreso
                      && e.tipo != TipoEventoLote.incorporacion
                  ? IconButton(
                      tooltip: 'Anular este registro',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: () => alAnular!(e),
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

/// Huevos apartados, puestas a incubar en curso y nacimientos.
class _PanelIncubaciones extends StatelessWidget {
  const _PanelIncubaciones({required this.d, this.alIncubar, this.alNacer});

  final LoteDetalle d;
  final VoidCallback? alIncubar;
  final ValueChanged<Incubacion>? alNacer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final i = d.indicadores;
    final hoy = DateTime.now();
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.l - 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Incubación', style: t.titleMedium)),
            if (alIncubar != null)
              TextButton.icon(
                onPressed: alIncubar,
                icon: const Icon(Icons.egg_alt_outlined),
                label: const Text('Poner a incubar'),
              ),
          ]),
          Text(
            [
              '${formatearEntero(i.huevosIncubables)} huevos apartados para incubar',
              if (i.nacimientoPct != null) 'nacimiento ${formatearNumero(i.nacimientoPct!)} %',
            ].join(' · '),
            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
          ),
          for (final inc in d.incubaciones.take(8)) ...[
            const Divider(height: AgroEspacio.l),
            Row(children: [
              Icon(inc.enCurso ? Icons.hourglass_top_rounded : Icons.flutter_dash,
                  color: inc.enCurso ? esquema.primary : esquema.onSurfaceVariant),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${formatearEntero(inc.huevos)} huevos · ${inc.clueca ? 'clueca' : 'incubadora'}'
                    '${inc.comprados ? ' · comprados' : ''}',
                    style: t.bodyMedium,
                  ),
                  Text(
                    inc.enCurso
                        ? 'Puestos el ${formatearFecha(inc.fecha)} · nacen ~${formatearFecha(inc.eclosionProbable!)}'
                            '${_faltan(inc.faltan(hoy))}'
                        : [
                            '${formatearEntero(inc.nacidos!)} nacidos el ${formatearFecha(inc.fechaEclosion!)}',
                            if (inc.nacimientoPct != null) '${formatearNumero(inc.nacimientoPct!)} %',
                            if (inc.fertilidadPct != null) 'fertilidad ${formatearNumero(inc.fertilidadPct!)} %',
                            if (inc.loteCodigo != null)
                              inc.vendidos ? 'vendidos' : 'lote ${inc.loteCodigo}',
                          ].join(' · '),
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                  ),
                ]),
              ),
              if (inc.enCurso && alNacer != null)
                TextButton(onPressed: () => alNacer!(inc), child: const Text('Nacieron')),
            ]),
          ],
        ],
      ),
    );
  }

  static String _faltan(int? dias) => switch (dias) {
        null => '',
        > 1 => ' (faltan $dias días)',
        1 => ' (mañana)',
        0 => ' (hoy)',
        _ => ' (ya debieron nacer)',
      };
}

/// Registro sobre un lote. Devuelve el lote recalculado, o null si se canceló o quedó en cola.
class RegistroLoteSheet extends StatefulWidget {
  const RegistroLoteSheet({super.key, required this.api, required this.lote, this.huevosEnExistencia = 0});

  final ApiClient api;
  final Lote lote;

  /// Huevos recogidos (sin los rotos) que todavía no se vendieron.
  final int huevosEnExistencia;

  @override
  State<RegistroLoteSheet> createState() => _RegistroLoteSheetState();
}

class _RegistroLoteSheetState extends State<RegistroLoteSheet> {
  final _form = GlobalKey<FormState>();
  final _cantidad = TextEditingController();
  final _kg = TextEditingController();
  final _texto = TextEditingController(); // causa / alimento / comprador / producto / motivo
  final _numero = TextEditingController(); // precio / dosis / rotos
  final _guia = TextEditingController();
  final _extra = TextEditingController(); // gallos que salen / huevos para incubar
  Guia? _guiaElegida; // la guía SIGMAV que ampara la venta
  final _observacion = TextEditingController();
  final String _id = uuidV4();

  late TipoEventoLote _tipo = widget.lote.activo ? TipoEventoLote.mortalidad : TipoEventoLote.ventaHuevos;
  DateTime _fecha = DateTime.now();
  List<Producto>? _productos;
  String? _productoId;
  bool _enviando = false;
  String? _error;

  Lote get _l => widget.lote;
  bool get _postura => _l.proposito.ponedor;
  bool get _gallos => _l.proposito.conGallos;

  bool _esDeHuevos(TipoEventoLote t) => t == TipoEventoLote.produccionHuevos || t == TipoEventoLote.ventaHuevos;

  List<TipoEventoLote> get _tipos => [
        for (final t in TipoEventoLote.values)
          if (t.usuario && (!_esDeHuevos(t) || _postura) && (_l.activo || t == TipoEventoLote.ventaHuevos)) t,
      ];

  @override
  void dispose() {
    for (final c in [_cantidad, _kg, _texto, _numero, _guia, _extra, _observacion]) {
      c.dispose();
    }
    super.dispose();
  }

  void _elegir(TipoEventoLote t) {
    setState(() {
      _tipo = t;
      _error = null;
      for (final c in [_cantidad, _kg, _texto, _numero, _guia, _extra]) {
        c.clear();
      }
      _guiaElegida = null;
    });
    if (t.aplicaProducto && _productos == null) _cargarProductos();
  }

  Future<void> _cargarProductos() async {
    try {
      final r = await widget.api.leer('/api/sanidad/productos') as List<dynamic>;
      if (mounted) setState(() => _productos = [for (final p in r) Producto.desdeJson(p as Map<String, dynamic>)]);
    } on ApiException {
      if (mounted) setState(() => _productos = const []);
    }
  }

  String? get _textoLimpio => _texto.text.trim().isEmpty ? null : _texto.text.trim();

  int? get _extraNumero => leerNumero(_extra.text)?.round();

  Map<String, dynamic> _datos() => switch (_tipo) {
        TipoEventoLote.mortalidad => {'causa': ?_textoLimpio, 'machos': ?_extraNumero},
        TipoEventoLote.descarte => {'motivo': ?_textoLimpio, 'machos': ?_extraNumero},
        TipoEventoLote.alimento => {'alimento': ?_textoLimpio},
        TipoEventoLote.produccionHuevos => {
            'rotos': ?leerNumero(_numero.text)?.round(),
            'incubables': ?_extraNumero,
          },
        TipoEventoLote.ventaHuevos => {'precioUsd': ?leerNumero(_numero.text), 'comprador': ?_textoLimpio},
        TipoEventoLote.venta => {
            'precioUsd': ?leerNumero(_numero.text),
            'comprador': ?_textoLimpio,
            'machos': ?_extraNumero,
            if (_guiaElegida != null)
              'guiaId': _guiaElegida!.id
            else if (_guia.text.trim().isNotEmpty)
              'guiaMovilizacion': _guia.text.trim(),
          },
        TipoEventoLote.vacunacion || TipoEventoLote.tratamiento => {
            'productoId': ?_productoId,
            if (_productoId == null) 'producto': ?_textoLimpio,
            'dosis': ?leerNumero(_numero.text),
          },
        _ => {},
      };

  String _descripcion(int? cantidad, double? kg) => [
        _tipo.etiqueta,
        _l.codigo,
        if (cantidad != null)
          _esDeHuevos(_tipo)
              ? '${formatearEntero(cantidad)} huevos'
              : '${formatearEntero(cantidad)} ${nombreAnimales(_l.especieId, cantidad: cantidad)}',
        if (kg != null) _tipo == TipoEventoLote.pesada ? formatearKg(kg) : '${formatearNumero(kg)} kg',
      ].join(' · ');

  /// La fecha elegida cae en el retiro de huevo vigente (uno de antes lo valida el servidor).
  bool get _enRetiroHuevo {
    final hasta = _l.retiroHuevoHasta;
    if (hasta == null) return false;
    final dia = DateTime(_fecha.year, _fecha.month, _fecha.day);
    final hoy = DateTime.now();
    return !dia.isBefore(DateTime(hoy.year, hoy.month, hoy.day)) && !dia.isAfter(hasta);
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final cantidad = leerNumero(_cantidad.text)?.round();
    final kg = leerNumero(_kg.text);
    if (_tipo.esSalida && cantidad != null && cantidad > _l.cantidadActual) {
      setState(() => _error = 'El lote tiene ${formatearEntero(_l.cantidadActual)} ${_l.animales}');
      return;
    }
    if (_tipo == TipoEventoLote.ventaHuevos && _enRetiroHuevo) {
      setState(() => _error = 'Los huevos están en retiro hasta el ${formatearFecha(_l.retiroHuevoHasta!)}: '
          'no se pueden vender para consumo');
      return;
    }
    if (_tipo == TipoEventoLote.ventaHuevos && cantidad != null && cantidad > widget.huevosEnExistencia) {
      setState(() => _error = 'Hay ${formatearEntero(widget.huevosEnExistencia)} huevos aptos sin vender');
      return;
    }
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola(
        '/api/lotes/${_l.id}/eventos',
        {
          'id': _id,
          'tipo': _tipo.codigo,
          'fecha': instanteIso(_fecha),
          'cantidad': ?cantidad,
          'kg': ?kg,
          'datos': _datos(),
          if (_observacion.text.trim().isNotEmpty) 'observacion': _observacion.text.trim(),
        },
        descripcion: _descripcion(cantidad, kg),
        animalId: _l.id,
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(LoteDetalle.desdeJson(respuesta as Map<String, dynamic>));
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

  String? _entero(String? v, {required bool requerido, String mensaje = 'Indica la cantidad'}) {
    if (v == null || v.trim().isEmpty) return requerido ? mensaje : null;
    final n = leerNumero(v);
    return (n == null || n < 1 || n != n.roundToDouble()) ? 'Número entero mayor que 0' : null;
  }

  String? _decimal(String? v, {required bool requerido, double max = 1000000, String mensaje = 'Requerido'}) {
    if (v == null || v.trim().isEmpty) return requerido ? mensaje : null;
    final n = leerNumero(v);
    return (n == null || n <= 0 || n > max) ? 'Valor no válido' : null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar en el lote', style: t.headlineSmall),
              Text('${_l.codigo} · ${formatearEntero(_l.cantidadActual)} ${_l.animales}',
                  style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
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
                      onSelected: (_) => _elegir(tipo),
                    ),
                ],
              ),
              const SizedBox(height: AgroEspacio.l),
              CampoFecha(
                etiqueta: 'Fecha',
                valor: _fecha,
                primera: _l.fechaIngreso,
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha),
              ),
              sep,
              ..._campos(),
              TextFormField(
                controller: _observacion,
                decoration: InputDecoration(
                  labelText: _tipo == TipoEventoLote.observacion ? 'Observación' : 'Observación (opcional)',
                ),
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                validator: (v) =>
                    _tipo == TipoEventoLote.observacion && (v?.trim().isEmpty ?? true) ? 'Escribe la observación' : null,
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

  List<Widget> _campos() {
    const sep = SizedBox(height: AgroEspacio.m);
    final unidad = nombreAnimales(_l.especieId);
    Widget cantidad(String etiqueta, {bool requerido = true, String? sufijo}) => TextFormField(
          controller: _cantidad,
          decoration: InputDecoration(labelText: etiqueta, suffixText: sufijo ?? unidad),
          keyboardType: TextInputType.number,
          validator: (v) => _entero(v, requerido: requerido),
        );
    Widget texto(String etiqueta, {String? pista}) => TextFormField(
          controller: _texto,
          decoration: InputDecoration(labelText: etiqueta, hintText: pista),
          textCapitalization: TextCapitalization.sentences,
        );

    // En reproductoras y patio: cuántos de los que salen son gallos.
    final gallos = _gallos
        ? <Widget>[
            TextFormField(
              controller: _extra,
              decoration: const InputDecoration(labelText: 'De ellos, gallos (opcional)'),
              keyboardType: TextInputType.number,
              validator: (v) => _entero(v, requerido: false),
            ),
            sep,
          ]
        : const <Widget>[];

    switch (_tipo) {
      case TipoEventoLote.mortalidad:
        return [
          cantidad('Murieron'),
          sep,
          ...gallos,
          texto('Causa (opcional)', pista: 'Ej. calor, ascitis, aplastamiento'),
          sep,
        ];
      case TipoEventoLote.descarte:
        return [cantidad('Descartados'), sep, ...gallos, texto('Motivo (opcional)'), sep];
      case TipoEventoLote.alimento:
        return [
          TextFormField(
            controller: _kg,
            decoration: const InputDecoration(labelText: 'Alimento consumido', suffixText: 'kg'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => _decimal(v, requerido: true, mensaje: 'Indica los kg'),
          ),
          sep,
          texto('Alimento (opcional)', pista: 'Ej. iniciador, engorde, ponedora'),
          sep,
        ];
      case TipoEventoLote.pesada:
        return [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextFormField(
                controller: _kg,
                decoration: const InputDecoration(labelText: 'Peso promedio', suffixText: 'kg', helperText: 'Por animal'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _decimal(v, requerido: true, max: 400, mensaje: 'Indica el peso'),
              ),
            ),
            const SizedBox(width: AgroEspacio.m),
            Expanded(child: cantidad('Pesados (muestra)', requerido: false)),
          ]),
          sep,
        ];
      case TipoEventoLote.produccionHuevos:
        return [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: cantidad('Huevos recogidos', sufijo: 'huevos')),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: TextFormField(
                controller: _numero,
                decoration: const InputDecoration(labelText: 'Rotos (opcional)'),
                keyboardType: TextInputType.number,
                validator: (v) => _entero(v, requerido: false),
              ),
            ),
          ]),
          if (_gallos) ...[
            sep,
            TextFormField(
              controller: _extra,
              decoration: const InputDecoration(
                labelText: 'Apartados para incubar (opcional)',
                helperText: 'Huevo fértil: no cuenta como huevo de mesa',
              ),
              keyboardType: TextInputType.number,
              validator: (v) => _entero(v, requerido: false),
            ),
          ],
          if (_l.retiroHuevoHasta != null) ...[
            const SizedBox(height: AgroEspacio.xs),
            Text(
              'Retiro hasta el ${formatearFecha(_l.retiroHuevoHasta!)}: los recogidos en esos días se descartan '
              '(no cuentan para la venta)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
          sep,
        ];
      case TipoEventoLote.ventaHuevos:
        return [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: cantidad('Huevos vendidos', sufijo: 'huevos')),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: TextFormField(
                controller: _numero,
                decoration: const InputDecoration(labelText: 'Precio total', prefixText: 'USD '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _decimal(v, requerido: true, mensaje: 'Indica el precio'),
              ),
            ),
          ]),
          const SizedBox(height: AgroEspacio.xs),
          Text(
            'Aptos sin vender: ${formatearEntero(widget.huevosEnExistencia)} huevos · un cartón son 30',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          if (_l.retiroHuevoHasta != null) ...[
            const SizedBox(height: AgroEspacio.xs),
            Text(
              'En retiro hasta el ${formatearFecha(_l.retiroHuevoHasta!)}: hasta entonces no se venden',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
          sep,
          texto('Comprador (opcional)'),
          sep,
        ];
      case TipoEventoLote.venta:
        return [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: cantidad('Vendidos')),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: TextFormField(
                controller: _kg,
                decoration: const InputDecoration(labelText: 'Peso total (opcional)', suffixText: 'kg'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _decimal(v, requerido: false),
              ),
            ),
          ]),
          sep,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextFormField(
                controller: _numero,
                decoration: const InputDecoration(labelText: 'Precio total (opcional)', prefixText: 'USD '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _decimal(v, requerido: false),
              ),
            ),
            const SizedBox(width: AgroEspacio.m),
            Expanded(child: texto('Comprador (opcional)')),
          ]),
          sep,
          ...gallos,
          CampoGuiaVenta(
            guia: _guiaElegida,
            alElegir: () async {
              final g = await elegirGuiaVenta(context,
                  api: widget.api, establecimientoId: _l.establecimientoId, lote: _l);
              if (g != null && mounted) setState(() => _guiaElegida = g);
            },
            alQuitar: () => setState(() => _guiaElegida = null),
          ),
          if (_guiaElegida == null) ...[
            const SizedBox(height: AgroEspacio.s),
            TextFormField(
              controller: _guia,
              decoration: InputDecoration(
                labelText: widget.api.exigirGuiaVenta ? 'O solo el N° de guía' : 'O solo el N° de guía (opcional)',
                helperText: widget.api.exigirGuiaVenta
                    ? 'La cuenta exige la guía SIGMAV en las ventas'
                    : 'La guía SIGMAV es obligatoria para trasladar animales',
              ),
              validator: (v) => widget.api.exigirGuiaVenta && _guiaElegida == null && (v?.trim().isEmpty ?? true)
                  ? 'Elige la guía o escribe su número'
                  : null,
            ),
          ],
          sep,
        ];
      case TipoEventoLote.vacunacion:
      case TipoEventoLote.tratamiento:
        final productos = _productos;
        return [
          if (productos == null)
            const LinearProgressIndicator()
          else if (productos.isNotEmpty) ...[
            DropdownButtonFormField<String?>(
              initialValue: _productoId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Producto del botiquín',
                helperText: 'Toma del botiquín el retiro y el costo',
              ),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Otro (escribir el nombre)')),
                for (final p in productos)
                  DropdownMenuItem<String?>(value: p.id, child: Text('${p.nombre} · ${p.retiroTexto}')),
              ],
              onChanged: (v) => setState(() => _productoId = v),
            ),
            sep,
          ],
          if (_productoId == null) ...[
            TextFormField(
              controller: _texto,
              decoration: const InputDecoration(labelText: 'Producto', hintText: 'Ej. Newcastle + Bronquitis'),
              validator: (v) => _productoId == null && (v?.trim().isEmpty ?? true) ? 'Indica el producto' : null,
            ),
            sep,
          ],
          TextFormField(
            controller: _numero,
            decoration: const InputDecoration(labelText: 'Dosis total del lote (opcional)'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => _decimal(v, requerido: false),
          ),
          sep,
        ];
      default:
        return const [];
    }
  }
}
