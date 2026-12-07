import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/fondo_hierbas.dart';
import '../../ui/graficas.dart';
import '../../ui/periodos.dart';
import '../../ui/tarjeta_indicador.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../lotes/lote_page.dart';
import '../produccion/animal_page.dart';
import 'gasto_detalle_sheet.dart';
import 'modelos.dart';
import 'notas_entrega.dart';
import 'nuevo_gasto_sheet.dart';

/// Finanzas internas (5a): resumen con balance, gastos, ventas y notas de entrega.
/// Solo la ven ADMIN y GERENTE.
class FinanzasPage extends StatefulWidget {
  const FinanzasPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<FinanzasPage> createState() => _FinanzasPageState();
}

class _FinanzasPageState extends State<FinanzasPage> {
  List<Establecimiento> _fincas = const [];
  String? _fincaId;

  /// Se incrementa al registrar o anular un gasto: las pestañas recargan.
  int _version = 0;

  ApiClient get _api => widget.sesion.api;

  @override
  void initState() {
    super.initState();
    _cargarFincas();
  }

  Future<void> _cargarFincas() async {
    try {
      final r = await _api.get('/api/establecimientos') as List<dynamic>;
      if (mounted) setState(() => _fincas = [for (final e in r) Establecimiento.desdeJson(e as Map<String, dynamic>)]);
    } on ApiException {
      // Sin la lista, el filtro por finca no aparece; el resto funciona.
    }
  }

  Future<void> _nuevoGasto() async {
    final creado = await mostrarNuevoGasto(context, api: _api, fincas: _fincas, fincaInicial: _fincaId);
    if (creado != null && mounted) {
      setState(() => _version++);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gasto registrado: USD ${formatearMonto(creado.totalUsd)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _nuevoGasto,
          icon: const Icon(Icons.add),
          label: const Text('Registrar gasto'),
        ),
        body: FondoHierbas(
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 0),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AgroEspacio.m,
                    runSpacing: AgroEspacio.s,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Finanzas', style: t.headlineSmall),
                          Text('Montos en USD · los gastos en bolívares se convierten con su tasa BCV',
                              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
                        ],
                      ),
                      if (_fincas.isNotEmpty)
                        SizedBox(
                          width: 260,
                          child: DropdownButtonFormField<String?>(
                            initialValue: _fincaId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Establecimiento', isDense: true),
                            items: [
                              const DropdownMenuItem<String?>(value: null, child: Text('Toda la empresa')),
                              for (final f in _fincas) DropdownMenuItem<String?>(value: f.id, child: Text(f.nombre)),
                            ],
                            onChanged: (v) => setState(() => _fincaId = v),
                          ),
                        ),
                    ],
                  ),
                ),
                const TabBar(
                  tabAlignment: TabAlignment.start,
                  isScrollable: true,
                  tabs: [Tab(text: 'Resumen'), Tab(text: 'Gastos'), Tab(text: 'Ventas'), Tab(text: 'Notas')],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _ResumenTab(api: _api, fincaId: _fincaId, version: _version),
                      _GastosTab(
                        api: _api,
                        fincaId: _fincaId,
                        version: _version,
                        alCambiar: () => setState(() => _version++),
                      ),
                      _VentasTab(sesion: widget.sesion, fincas: _fincas, fincaId: _fincaId, version: _version),
                      _NotasTab(
                        api: _api,
                        fincas: _fincas,
                        fincaId: _fincaId,
                        version: _version,
                        alCambiar: () => setState(() => _version++),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Carga genérica que se repite al cambiar el filtro o la versión.
mixin _Recargable<W extends StatefulWidget, T> on State<W> {
  T? datos;
  String? error;
  bool cargando = true;

  Future<T> consultar();

  Future<void> recargar() async {
    setState(() => cargando = true);
    try {
      final d = await consultar();
      if (mounted) {
        setState(() {
          datos = d;
          error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.mensaje);
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  Widget envolver(Widget Function(T datos) contenido) {
    if (error != null && datos == null) {
      return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
        PanelEstado(
          icono: Icons.cloud_off_outlined,
          titulo: 'No se pudieron cargar los datos',
          texto: error!,
          accion: OutlinedButton(onPressed: recargar, child: const Text('Reintentar')),
        ),
      ]);
    }
    if (datos == null) return const Center(child: CircularProgressIndicator());
    // Durante una recarga se mantiene lo anterior atenuado (sin saltos).
    return AnimatedOpacity(
      opacity: cargando ? 0.5 : 1,
      duration: const Duration(milliseconds: 150),
      child: RefreshIndicator(onRefresh: recargar, child: contenido(datos as T)),
    );
  }
}

// =============================================================================
// Resumen
// =============================================================================

class _ResumenTab extends StatefulWidget {
  const _ResumenTab({required this.api, required this.fincaId, required this.version});

  final ApiClient api;
  final String? fincaId;
  final int version;

  @override
  State<_ResumenTab> createState() => _ResumenTabState();
}

class _ResumenTabState extends State<_ResumenTab> with _Recargable<_ResumenTab, ResumenFinanciero> {
  Periodo _periodo = Periodo.mes;
  bool _tabla = false;

  @override
  void initState() {
    super.initState();
    recargar();
  }

  @override
  void didUpdateWidget(_ResumenTab old) {
    super.didUpdateWidget(old);
    if (old.fincaId != widget.fincaId || old.version != widget.version) recargar();
  }

  @override
  Future<ResumenFinanciero> consultar() async {
    final q = 'periodo=${_periodo.codigo}${widget.fincaId == null ? '' : '&establecimientoId=${widget.fincaId}'}';
    return ResumenFinanciero.desdeJson(await widget.api.get('/api/finanzas/resumen?$q') as Map<String, dynamic>);
  }

  @override
  Widget build(BuildContext context) => envolver(_contenido);

  Widget _contenido(ResumenFinanciero r) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final p = r.periodos;
    final hayMovimiento = p.any((x) => x.tieneMovimiento);

    // Último periodo con movimiento, comparado contra el inmediatamente anterior.
    final i = p.lastIndexWhere((x) => x.tieneMovimiento);
    final actual = i >= 0 ? p[i] : p.last;
    final previo = i > 0 ? p[i - 1] : null;
    final vs = previo == null ? null : 'vs ${etiquetaLarga(_periodo, previo.inicio)}';
    String? delta(double a, double? b) => b == null ? null : '${a - b >= 0 ? '+' : '-'}USD ${formatearMonto((a - b).abs())}';
    final sinPrecio = p.fold<int>(0, (s, x) => s + x.ventasSinPrecio);

    return ListView(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<Periodo>(
                    segments: [for (final x in Periodo.values) ButtonSegment(value: x, label: Text(x.etiqueta))],
                    selected: {_periodo},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) {
                      setState(() => _periodo = s.first);
                      recargar();
                    },
                  ),
                ),
                const SizedBox(height: AgroEspacio.m),
                if (!hayMovimiento)
                  const PanelEstado(
                    icono: Icons.receipt_long_outlined,
                    titulo: 'Sin movimientos en este rango',
                    texto: 'Registra tus gastos con el botón de abajo. Las ventas aparecen solas cuando '
                        'registras el evento "Venta" en la ficha de un animal.',
                  )
                else ...[
                  FilaTarjetas(tarjetas: [
                    TarjetaIndicador(
                      etiqueta: 'Balance',
                      periodo: capitalizar(etiquetaLarga(_periodo, actual.inicio)),
                      valor: '${actual.balanceUsd < 0 ? '-' : ''}USD ${formatearMonto(actual.balanceUsd.abs())}',
                      delta: previo == null ? null : actual.balanceUsd - previo.balanceUsd,
                      deltaTexto: delta(actual.balanceUsd, previo?.balanceUsd),
                      vs: vs,
                    ),
                    TarjetaIndicador(
                      etiqueta: 'Ventas',
                      periodo: capitalizar(etiquetaLarga(_periodo, actual.inicio)),
                      valor: 'USD ${formatearMonto(actual.ventasUsd)}',
                      delta: previo == null ? null : actual.ventasUsd - previo.ventasUsd,
                      deltaTexto: delta(actual.ventasUsd, previo?.ventasUsd),
                      vs: vs,
                      nota: '${actual.cabezasVendidas} cabezas · ${formatearNumero(actual.kgVendidos)} kg',
                    ),
                    TarjetaIndicador(
                      etiqueta: 'Gastos',
                      periodo: capitalizar(etiquetaLarga(_periodo, actual.inicio)),
                      valor: 'USD ${formatearMonto(actual.gastosUsd)}',
                      delta: previo == null ? null : actual.gastosUsd - previo.gastosUsd,
                      deltaTexto: delta(actual.gastosUsd, previo?.gastosUsd),
                      vs: vs,
                      subirEsBueno: false,
                    ),
                  ]),
                  if (actual.alquileresCobradosUsd != 0 || actual.alquileresPagadosUsd != 0) ...[
                    const SizedBox(height: AgroEspacio.s),
                    Row(children: [
                      Icon(Icons.handshake_outlined, size: 18, color: esquema.onSurfaceVariant),
                      const SizedBox(width: AgroEspacio.s),
                      Expanded(
                        child: Text(
                          'El balance incluye alquileres: cobrados USD ${formatearMonto(actual.alquileresCobradosUsd)}'
                          ' · pagados USD ${formatearMonto(actual.alquileresPagadosUsd)}. No cargues esos pagos '
                          'también como gasto.',
                          style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                        ),
                      ),
                    ]),
                  ],
                  if (sinPrecio > 0) ...[
                    const SizedBox(height: AgroEspacio.s),
                    Row(children: [
                      Icon(Icons.info_outline, size: 18, color: esquema.onSurfaceVariant),
                      const SizedBox(width: AgroEspacio.s),
                      Expanded(
                        child: Text(
                          '$sinPrecio ${sinPrecio == 1 ? 'venta no tiene' : 'ventas no tienen'} precio registrado: '
                          'el balance las cuenta en cero.',
                          style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                        ),
                      ),
                    ]),
                  ],
                  const SizedBox(height: AgroEspacio.s),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _tabla = !_tabla),
                      icon: Icon(_tabla ? Icons.bar_chart_rounded : Icons.table_rows_outlined),
                      label: Text(_tabla ? 'Ver gráficas' : 'Ver como tabla'),
                    ),
                  ),
                  if (_tabla) _tablaResumen(r) else ..._graficas(r),
                  const SizedBox(height: AgroEspacio.m),
                  if (r.gastosPorCategoria.isNotEmpty) _categorias(r),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _graficas(ResumenFinanciero r) {
    final p = r.periodos;
    final etiquetas = [for (final x in p) etiquetaCorta(_periodo, x.inicio)];
    List<String> tooltip(int i) => [
          capitalizar(etiquetaLarga(_periodo, p[i].inicio)),
          'Ventas USD ${formatearMonto(p[i].ventasUsd)}',
          'Gastos USD ${formatearMonto(p[i].gastosUsd)}',
          if (p[i].alquileresNetoUsd != 0) 'Alquileres (neto) USD ${formatearMonto(p[i].alquileresNetoUsd)}',
          'Balance USD ${formatearMonto(p[i].balanceUsd)}',
          if (p[i].cabezasVendidas > 0) '${p[i].cabezasVendidas} cabezas vendidas',
        ];
    String compacto(double v) => v.abs() >= 1000 ? '${formatearNumero(v / 1000)} mil' : formatearNumero(v, decimales: 0);
    Widget tarjeta(String titulo, String subtitulo, List<double?> valores) => Padding(
          padding: const EdgeInsets.only(bottom: AgroEspacio.m),
          child: PanelVidrio(
            padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.m, AgroEspacio.m, AgroEspacio.s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: Theme.of(context).textTheme.titleMedium),
                Text(subtitulo,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: AgroEspacio.m),
                GraficaColumnas(
                  valores: valores,
                  etiquetas: etiquetas,
                  formatearValor: compacto,
                  tooltip: tooltip,
                  descripcion: '$titulo por ${_periodo.singular}. Usa las flechas para recorrer los periodos, '
                      'o la vista de tabla.',
                ),
              ],
            ),
          ),
        );
    // Una medida por gráfica (nunca dos escalas en el mismo eje).
    return [
      tarjeta('Balance por ${_periodo.singular}', 'USD · ventas y alquileres cobrados menos gastos y alquileres pagados (negativo = pérdida)',
          [for (final x in p) x.tieneMovimiento ? x.balanceUsd : null]),
      tarjeta('Ventas por ${_periodo.singular}', 'USD', [for (final x in p) x.ventasUsd == 0 ? null : x.ventasUsd]),
      tarjeta('Gastos por ${_periodo.singular}', 'USD', [for (final x in p) x.gastosUsd == 0 ? null : x.gastosUsd]),
    ];
  }

  /// Gastos del rango por categoría, como barras ordenadas de mayor a menor.
  Widget _categorias(ResumenFinanciero r) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final colores = ColoresGrafica.de(context);
    final maximo = r.gastosPorCategoria.first.$2;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('¿En qué se fue el dinero?', style: t.titleMedium),
          Text('Gastos por categoría en todo el rango · total USD ${formatearMonto(r.totalGastosUsd)}',
              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          const SizedBox(height: AgroEspacio.m),
          for (final (categoria, monto) in r.gastosPorCategoria)
            Padding(
              padding: const EdgeInsets.only(bottom: AgroEspacio.s + 2),
              child: Semantics(
                label: '${categoria.etiqueta}: USD ${formatearMonto(monto)}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(categoria.icono, size: 16, color: esquema.onSurfaceVariant),
                      const SizedBox(width: AgroEspacio.s),
                      Expanded(child: Text(categoria.etiqueta, style: t.bodyMedium)),
                      Text('USD ${formatearMonto(monto)}',
                          style: t.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      SizedBox(
                        width: 48,
                        child: Text('${(monto * 100 / r.totalGastosUsd).round()} %',
                            textAlign: TextAlign.end, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    LayoutBuilder(
                      builder: (_, c) => Container(
                        height: 8,
                        width: c.maxWidth * (monto / maximo),
                        decoration: BoxDecoration(color: colores.serie, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tablaResumen(ResumenFinanciero r) {
    final numeros = Theme.of(context).textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return PanelVidrio(
      padding: const EdgeInsets.symmetric(vertical: AgroEspacio.s),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('Periodo')),
            DataColumn(label: Text('Ventas USD'), numeric: true),
            DataColumn(label: Text('Gastos USD'), numeric: true),
            DataColumn(label: Text('Alquileres USD'), numeric: true, tooltip: 'Cobrados menos pagados'),
            DataColumn(label: Text('Balance USD'), numeric: true),
            DataColumn(label: Text('Cabezas'), numeric: true),
            DataColumn(label: Text('Kg vendidos'), numeric: true),
          ],
          rows: [
            for (final x in r.periodos.reversed)
              DataRow(cells: [
                DataCell(Text(capitalizar(etiquetaLarga(_periodo, x.inicio)))),
                DataCell(Text(formatearMonto(x.ventasUsd), style: numeros)),
                DataCell(Text(formatearMonto(x.gastosUsd), style: numeros)),
                DataCell(Text(formatearMonto(x.alquileresNetoUsd), style: numeros)),
                DataCell(Text(formatearMonto(x.balanceUsd), style: numeros)),
                DataCell(Text('${x.cabezasVendidas}', style: numeros)),
                DataCell(Text(formatearNumero(x.kgVendidos), style: numeros)),
              ]),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Gastos
// =============================================================================

class _GastosTab extends StatefulWidget {
  const _GastosTab({required this.api, required this.fincaId, required this.version, required this.alCambiar});

  final ApiClient api;
  final String? fincaId;
  final int version;
  final VoidCallback alCambiar;

  @override
  State<_GastosTab> createState() => _GastosTabState();
}

class _GastosTabState extends State<_GastosTab> with _Recargable<_GastosTab, List<Gasto>> {
  @override
  void initState() {
    super.initState();
    recargar();
  }

  @override
  void didUpdateWidget(_GastosTab old) {
    super.didUpdateWidget(old);
    if (old.fincaId != widget.fincaId || old.version != widget.version) recargar();
  }

  @override
  Future<List<Gasto>> consultar() async {
    final q = widget.fincaId == null ? '' : '?establecimientoId=${widget.fincaId}';
    final r = await widget.api.get('/api/finanzas/gastos$q') as List<dynamic>;
    return [for (final g in r) Gasto.desdeJson(g as Map<String, dynamic>)];
  }

  Future<void> _abrir(Gasto g) async {
    final cambio = await mostrarDetalleGasto(context, api: widget.api, gasto: g);
    if (cambio == true) widget.alCambiar();
  }

  @override
  Widget build(BuildContext context) => envolver((lista) {
        final t = Theme.of(context).textTheme;
        final esquema = Theme.of(context).colorScheme;
        final vigentes = lista.where((g) => !g.anulado);
        final total = vigentes.fold<double>(0, (s, g) => s + g.totalUsd);
        return ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
          children: [
            Text('Últimos 3 meses · ${vigentes.length} gastos · USD ${formatearMonto(total)}',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.s),
            if (lista.isEmpty)
              const PanelEstado(
                icono: Icons.receipt_long_outlined,
                titulo: 'Sin gastos registrados',
                texto: 'Carga la factura de la agropecuaria, la consulta del veterinario, el gasoil o la nómina '
                    'con "Registrar gasto".',
              ),
            for (final g in lista)
              Padding(
                padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                child: FilaGasto(gasto: g, alTocar: () => _abrir(g)),
              ),
          ],
        );
      });
}

class FilaGasto extends StatelessWidget {
  const FilaGasto({super.key, required this.gasto, required this.alTocar});

  final Gasto gasto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final g = gasto;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final tachado = g.anulado ? TextDecoration.lineThrough : null;
    final detalle = [
      formatearFecha(g.fecha),
      g.establecimientoNombre ?? 'General',
      if (g.numeroDocumento != null) 'Fact. ${g.numeroDocumento}',
    ].join(' · ');

    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: esquema.primary.withValues(alpha: 0.12),
              child: Icon(g.categorias.first.icono, color: esquema.primary, size: 20),
            ),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.titulo,
                      style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600, decoration: tachado),
                      overflow: TextOverflow.ellipsis),
                  Text(detalle, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis),
                  Text(g.categorias.map((c) => c.etiqueta).join(', '),
                      style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (g.anulado)
                  Etiqueta('Anulado', color: esquema.error)
                else
                  Text('USD ${formatearMonto(g.totalUsd)}', style: t.titleSmall),
                if (g.moneda == Moneda.ves)
                  Text('Bs ${formatearMonto(g.total)}',
                      style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant, decoration: tachado)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Ventas
// =============================================================================

class _VentasTab extends StatefulWidget {
  const _VentasTab({required this.sesion, required this.fincas, required this.fincaId, required this.version});

  final Sesion sesion;
  final List<Establecimiento> fincas;
  final String? fincaId;
  final int version;

  @override
  State<_VentasTab> createState() => _VentasTabState();
}

class _VentasTabState extends State<_VentasTab> with _Recargable<_VentasTab, List<Venta>> {
  @override
  void initState() {
    super.initState();
    recargar();
  }

  @override
  void didUpdateWidget(_VentasTab old) {
    super.didUpdateWidget(old);
    if (old.fincaId != widget.fincaId || old.version != widget.version) recargar();
  }

  @override
  Future<List<Venta>> consultar() async {
    final q = widget.fincaId == null ? '' : '?establecimientoId=${widget.fincaId}';
    final r = await widget.sesion.api.get('/api/finanzas/ventas$q') as List<dynamic>;
    return [for (final v in r) Venta.desdeJson(v as Map<String, dynamic>)];
  }

  void _abrir(Venta v) {
    if (v.loteId != null) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => LotePage(sesion: widget.sesion, loteId: v.loteId!),
      ));
      return;
    }
    final finca = widget.fincas.where((f) => f.id == v.establecimientoId).firstOrNull;
    if (finca == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AnimalPage(sesion: widget.sesion, animalId: v.animalId!, establecimiento: finca),
    ));
  }

  @override
  Widget build(BuildContext context) => envolver((lista) {
        final t = Theme.of(context).textTheme;
        final esquema = Theme.of(context).colorScheme;
        final total = lista.fold<double>(0, (s, v) => s + (v.precioUsd ?? 0));
        final kg = lista.fold<double>(0, (s, v) => s + (v.pesoKg ?? 0));
        final cabezas = lista.where((v) => v.tipo != TipoVenta.huevos).fold<int>(0, (s, v) => s + v.cantidad);
        final huevos = lista.where((v) => v.tipo == TipoVenta.huevos).fold<int>(0, (s, v) => s + v.cantidad);
        return ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
          children: [
            Text(
                [
                  'Últimos 12 meses',
                  '${formatearNumero(cabezas, decimales: 0)} cabezas',
                  '${formatearNumero(kg)} kg',
                  if (huevos > 0) '${formatearNumero(huevos, decimales: 0)} huevos',
                  'USD ${formatearMonto(total)}',
                ].join(' · '),
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.s),
            if (lista.isEmpty)
              const PanelEstado(
                icono: Icons.sell_outlined,
                titulo: 'Sin ventas registradas',
                texto: 'Las ventas se registran desde la ficha de cada animal o lote con el registro "Venta" '
                    '(precio, peso, comprador y guía SIGMAV) y, en postura, con "Venta de huevos".',
              ),
            for (final v in lista)
              Padding(
                padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                child: FilaTranslucida(
                  alTocar: () => _abrir(v),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: esquema.primary.withValues(alpha: 0.12),
                          child: Icon(v.tipo == TipoVenta.huevos ? Icons.egg_outlined : Icons.sell_outlined,
                              color: esquema.primary, size: 20),
                        ),
                        const SizedBox(width: AgroEspacio.m),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tituloVenta(v),
                                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                              Text(
                                [
                                  formatearFecha(v.fecha),
                                  v.comprador ?? 'Comprador sin registrar',
                                  if (v.guiaMovilizacion != null) 'Guía ${v.guiaMovilizacion}',
                                  if (v.notaNumero != null) 'Nota ${v.notaNumero}',
                                ].join(' · '),
                                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(v.precioUsd == null ? 'Sin precio' : 'USD ${formatearMonto(v.precioUsd!)}',
                                style: t.titleSmall),
                            Text(
                              [
                                if (v.pesoKg != null) '${formatearNumero(v.pesoKg!)} kg',
                                if (v.precioPorKg != null) 'USD ${formatearMonto(v.precioPorKg!)}/kg',
                              ].join(' · '),
                              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      });
}

// =============================================================================
// Notas de entrega
// =============================================================================

class _NotasTab extends StatefulWidget {
  const _NotasTab({
    required this.api,
    required this.fincas,
    required this.fincaId,
    required this.version,
    required this.alCambiar,
  });

  final ApiClient api;
  final List<Establecimiento> fincas;
  final String? fincaId;
  final int version;
  final VoidCallback alCambiar;

  @override
  State<_NotasTab> createState() => _NotasTabState();
}

class _NotasTabState extends State<_NotasTab> with _Recargable<_NotasTab, List<NotaResumen>> {
  bool _anuladas = false;

  @override
  void initState() {
    super.initState();
    recargar();
  }

  @override
  void didUpdateWidget(_NotasTab old) {
    super.didUpdateWidget(old);
    if (old.fincaId != widget.fincaId || old.version != widget.version) recargar();
  }

  @override
  Future<List<NotaResumen>> consultar() async {
    final q = [
      if (widget.fincaId != null) 'establecimientoId=${widget.fincaId}',
      if (_anuladas) 'incluirAnuladas=true',
    ];
    final r = await widget.api.get('/api/finanzas/notas${q.isEmpty ? '' : '?${q.join('&')}'}') as List<dynamic>;
    return [for (final n in r) NotaResumen.desdeJson(n as Map<String, dynamic>)];
  }

  Future<void> _ver(NotaEntrega nota) async {
    final anulada = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => NotaEntregaPage(api: widget.api, nota: nota),
    ));
    if (anulada == true) widget.alCambiar();
  }

  Future<void> _nueva() async {
    final nota = await Navigator.of(context).push<NotaEntrega>(MaterialPageRoute(
      builder: (_) => NuevaNotaPage(api: widget.api, fincas: widget.fincas, fincaId: widget.fincaId),
    ));
    if (nota == null || !mounted) return;
    widget.alCambiar();
    await _ver(nota);
  }

  Future<void> _abrir(NotaResumen n) async {
    try {
      final r = await widget.api.get('/api/finanzas/notas/${n.id}');
      if (mounted) await _ver(NotaEntrega.desdeJson(r as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) => envolver((lista) {
        final t = Theme.of(context).textTheme;
        final esquema = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
          children: [
            Text('Respaldo de las ventas mientras no haya máquina fiscal. $leyendaNoFiscal',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.s),
            Row(children: [
              OutlinedButton.icon(
                onPressed: _nueva,
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Nueva nota de entrega'),
              ),
              const Spacer(),
              Text('Anuladas', style: t.bodyMedium),
              Switch(
                value: _anuladas,
                onChanged: (v) {
                  setState(() => _anuladas = v);
                  recargar();
                },
              ),
            ]),
            const SizedBox(height: AgroEspacio.s),
            if (lista.isEmpty)
              const PanelEstado(
                icono: Icons.receipt_long_outlined,
                titulo: 'Sin notas de entrega',
                texto: 'Haz una nota con las ventas ya registradas para entregarla impresa o en PDF al comprador.',
              ),
            for (final n in lista)
              Padding(
                padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                child: FilaTranslucida(
                  alTocar: () => _abrir(n),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${n.numero} · ${n.receptor}',
                              style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis),
                          Text(
                            [
                              formatearFecha(n.fecha),
                              n.finca,
                              '${n.lineas} ${n.lineas == 1 ? 'venta' : 'ventas'}',
                            ].join(' · '),
                            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ]),
                      ),
                      if (n.anulada)
                        Etiqueta('Anulada', color: esquema.error)
                      else
                        Text('USD ${formatearMonto(n.totalUsd)}', style: t.titleSmall),
                    ]),
                  ),
                ),
              ),
          ],
        );
      });
}
