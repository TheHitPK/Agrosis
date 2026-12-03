import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/graficas.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import 'modelos.dart';

enum Periodo {
  semana('SEMANA', 'Semanas', 'semana'),
  mes('MES', 'Meses', 'mes'),
  anio('ANIO', 'Años', 'año');

  const Periodo(this.codigo, this.etiqueta, this.singular);
  final String codigo;
  final String etiqueta;
  final String singular;
}

/// Categorías bovinas (CategoriaBovina en el backend).
enum Categoria {
  vaca('VACA', 'Vacas'),
  novilla('NOVILLA', 'Novillas'),
  mauta('MAUTA', 'Mautas'),
  becerra('BECERRA', 'Becerras'),
  toro('TORO', 'Toros'),
  novillo('NOVILLO', 'Novillos'),
  maute('MAUTE', 'Mautes'),
  becerro('BECERRO', 'Becerros');

  const Categoria(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;
}

class PeriodoPeso {
  PeriodoPeso.desdeJson(Map<String, dynamic> j)
      : inicio = DateTime.parse(j['inicio'] as String),
        pesajes = j['pesajes'] as int,
        animales = j['animales'] as int,
        pesoPromedioKg = (j['pesoPromedioKg'] as num?)?.toDouble(),
        gdpPromedioKgDia = (j['gdpPromedioKgDia'] as num?)?.toDouble(),
        pesajesConGdp = j['pesajesConGdp'] as int,
        variacionGdpKgDia = (j['variacionGdpKgDia'] as num?)?.toDouble(),
        variacionPesoPct = (j['variacionPesoPct'] as num?)?.toDouble();

  final DateTime inicio;
  final int pesajes;
  final int animales;
  final double? pesoPromedioKg;
  final double? gdpPromedioKgDia;
  final int pesajesConGdp;
  final double? variacionGdpKgDia;
  final double? variacionPesoPct;
}

const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _mesesLargos = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// Etiqueta corta para el eje: "13/04", "abr", "2026".
String etiquetaCorta(Periodo p, DateTime d) => switch (p) {
      Periodo.semana => '${dosDigitos(d.day)}/${dosDigitos(d.month)}',
      Periodo.mes => d.month == 1 ? '${_meses[0]} ${d.year % 100}' : _meses[d.month - 1],
      Periodo.anio => '${d.year}',
    };

/// Etiqueta completa: "semana del 13/04/2026", "abril 2026", "2026".
String etiquetaLarga(Periodo p, DateTime d) => switch (p) {
      Periodo.semana => 'semana del ${formatearFecha(d)}',
      Periodo.mes => '${_mesesLargos[d.month - 1]} ${d.year}',
      Periodo.anio => '${d.year}',
    };

String _gdp(double v) => '${v >= 0 ? '+' : ''}${formatearNumero(v, decimales: 3)}';

/// Índices de pesaje del hato por semana, mes o año.
class IndicadoresPesoPage extends StatefulWidget {
  const IndicadoresPesoPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<IndicadoresPesoPage> createState() => _IndicadoresPesoPageState();
}

class _IndicadoresPesoPageState extends State<IndicadoresPesoPage> {
  Periodo _periodo = Periodo.mes;
  String? _rodeoId;
  Categoria? _categoria;
  List<Rodeo> _rodeos = const [];
  List<PeriodoPeso>? _datos;
  String? _error;
  bool _cargando = true;
  bool _verTabla = false;

  String get _ruta => '/api/establecimientos/${widget.establecimiento.id}';

  @override
  void initState() {
    super.initState();
    _cargarRodeos();
    _cargar();
  }

  Future<void> _cargarRodeos() async {
    try {
      final r = await widget.sesion.api.get('$_ruta/rodeos') as List<dynamic>;
      if (mounted) setState(() => _rodeos = [for (final x in r) Rodeo.desdeJson(x as Map<String, dynamic>)]);
    } on ApiException {
      // El filtro por rodeo es opcional: sin él la pantalla sigue funcionando.
    }
  }

  Future<void> _cargar() async {
    // Se conserva el render anterior (atenuado) mientras llega el nuevo: sin saltos.
    setState(() => _cargando = true);
    try {
      final q = 'periodo=${_periodo.codigo}'
          '${_rodeoId == null ? '' : '&rodeoId=$_rodeoId'}'
          '${_categoria == null ? '' : '&categoria=${_categoria!.codigo}'}';
      final j = await widget.sesion.api.get('$_ruta/indicadores/peso?$q') as Map<String, dynamic>;
      final lista = [for (final p in j['periodos'] as List<dynamic>) PeriodoPeso.desdeJson(p as Map<String, dynamic>)];
      if (mounted) {
        setState(() {
          _datos = lista;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final datos = _datos;
    return PantallaHierbas(
      titulo: 'Índices de peso',
      subtitulo: widget.establecimiento.nombre,
      cuerpo: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _filtros(),
                  const SizedBox(height: AgroEspacio.m),
                  if (_error != null && datos == null)
                    PanelEstado(
                      icono: Icons.cloud_off_outlined,
                      titulo: 'No se pudieron calcular los índices',
                      texto: _error!,
                      accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
                    )
                  else if (datos == null)
                    const Padding(
                      padding: EdgeInsets.all(AgroEspacio.xl),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (datos.every((p) => p.pesajes == 0))
                    PanelEstado(
                      icono: Icons.monitor_weight_outlined,
                      titulo: 'Sin pesajes en este rango',
                      texto: 'Registra pesadas desde la ficha de cada animal. Con dos pesadas de un mismo animal '
                          'ya se calcula su ganancia diaria.',
                    )
                  else
                    AnimatedOpacity(
                      opacity: _cargando ? 0.5 : 1,
                      duration: const Duration(milliseconds: 150),
                      child: _contenido(datos),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Una sola fila de filtros que gobierna todo lo de abajo.
  Widget _filtros() {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AgroEspacio.m,
          runSpacing: AgroEspacio.s,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: _controlesFiltro(),
        ),
        const SizedBox(height: AgroEspacio.s),
        Text(
          _categoria == null
              ? 'Los pesos al nacer no entran en el peso promedio; sí sirven para calcular la ganancia del becerro.'
              : 'Incluye a los animales que hoy son ${_categoria!.etiqueta.toLowerCase()}, '
                  'también en los periodos en que aún tenían otra categoría.',
          style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
        ),
      ],
    );
  }

  List<Widget> _controlesFiltro() {
    return [
        SegmentedButton<Periodo>(
          segments: [for (final p in Periodo.values) ButtonSegment(value: p, label: Text(p.etiqueta))],
          selected: {_periodo},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            setState(() => _periodo = s.first);
            _cargar();
          },
        ),
        if (_rodeos.isNotEmpty)
          SizedBox(
            width: 240,
            child: DropdownButtonFormField<String?>(
              initialValue: _rodeoId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Rodeo', isDense: true),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Todos los rodeos')),
                for (final r in _rodeos) DropdownMenuItem<String?>(value: r.id, child: Text(r.nombre)),
              ],
              onChanged: (v) {
                setState(() => _rodeoId = v);
                _cargar();
              },
            ),
          ),
        SizedBox(
          width: 200,
          child: DropdownButtonFormField<Categoria?>(
            initialValue: _categoria,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Categoría', isDense: true),
            items: [
              const DropdownMenuItem<Categoria?>(value: null, child: Text('Todas')),
              for (final c in Categoria.values) DropdownMenuItem<Categoria?>(value: c, child: Text(c.etiqueta)),
            ],
            onChanged: (v) {
              setState(() => _categoria = v);
              _cargar();
            },
          ),
        ),
      ];
  }

  Widget _contenido(List<PeriodoPeso> datos) {
    // Cada indicador usa el último periodo que tiene ESE dato: a principio de mes el
    // periodo en curso puede tener pocos pesajes y todavía ninguna GDP.
    int ultimoCon(bool Function(PeriodoPeso) tiene) => datos.lastIndexWhere(tiene);
    final iGdp = ultimoCon((p) => p.gdpPromedioKgDia != null);
    final iPeso = ultimoCon((p) => p.pesoPromedioKg != null);
    final iPesajes = ultimoCon((p) => p.pesajes > 0);
    String? vs(int i) => i > 0 ? 'vs ${etiquetaLarga(_periodo, datos[i - 1].inicio)}' : null;
    String periodoDe(int i) => _capitalizar(etiquetaLarga(_periodo, datos[i].inicio));

    final gdp = iGdp >= 0 ? datos[iGdp] : null;
    final peso = datos[iPeso];
    final pesajes = datos[iPesajes];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, c) {
          final tarjetas = [
            _TarjetaIndice(
              etiqueta: 'Ganancia diaria promedio',
              periodo: gdp == null ? null : periodoDe(iGdp),
              valor: gdp == null ? '—' : '${_gdp(gdp.gdpPromedioKgDia!)} kg/día',
              delta: gdp?.variacionGdpKgDia,
              deltaTexto: gdp?.variacionGdpKgDia == null ? null : '${_gdp(gdp!.variacionGdpKgDia!)} kg/día',
              vs: gdp == null ? null : vs(iGdp),
              nota: gdp == null ? 'Requiere dos pesajes de un mismo animal' : null,
            ),
            _TarjetaIndice(
              etiqueta: 'Peso promedio',
              periodo: periodoDe(iPeso),
              valor: '${formatearNumero(peso.pesoPromedioKg!)} kg',
              delta: peso.variacionPesoPct,
              deltaTexto: peso.variacionPesoPct == null
                  ? null
                  : '${peso.variacionPesoPct! >= 0 ? '+' : ''}${formatearNumero(peso.variacionPesoPct!)} %',
              vs: vs(iPeso),
            ),
            _TarjetaIndice(
              etiqueta: 'Animales pesados',
              periodo: periodoDe(iPesajes),
              valor: '${pesajes.animales}',
              nota: '${pesajes.pesajes} ${pesajes.pesajes == 1 ? 'pesaje' : 'pesajes'}',
            ),
          ];
          if (c.maxWidth < 620) {
            return Column(children: [
              for (final w in tarjetas) Padding(padding: const EdgeInsets.only(bottom: AgroEspacio.s), child: w),
            ]);
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tarjetas.length; i++) ...[
                  if (i > 0) const SizedBox(width: AgroEspacio.s),
                  Expanded(child: tarjetas[i]),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: AgroEspacio.m),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() => _verTabla = !_verTabla),
            icon: Icon(_verTabla ? Icons.bar_chart_rounded : Icons.table_rows_outlined),
            label: Text(_verTabla ? 'Ver gráficas' : 'Ver como tabla'),
          ),
        ),
        if (_verTabla) _tabla(datos) else ..._graficas(datos),
      ],
    );
  }

  List<Widget> _graficas(List<PeriodoPeso> datos) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final etiquetas = [for (final p in datos) etiquetaCorta(_periodo, p.inicio)];

    List<String> tooltip(int i) {
      final p = datos[i];
      return [
        _capitalizar(etiquetaLarga(_periodo, p.inicio)),
        if (p.gdpPromedioKgDia != null) 'GDP ${_gdp(p.gdpPromedioKgDia!)} kg/día',
        if (p.variacionGdpKgDia != null) 'vs anterior ${_gdp(p.variacionGdpKgDia!)} kg/día',
        if (p.pesoPromedioKg != null) 'Peso promedio ${formatearNumero(p.pesoPromedioKg!)} kg',
        '${p.animales} animales · ${p.pesajes} pesajes',
      ];
    }

    final puntosPeso = [
      for (var i = 0; i < datos.length; i++)
        if (datos[i].pesoPromedioKg != null) PuntoGrafica(i.toDouble(), datos[i].pesoPromedioKg!),
    ];
    final indicesPeso = [
      for (var i = 0; i < datos.length; i++)
        if (datos[i].pesoPromedioKg != null) i,
    ];
    final cadaX = (datos.length / 6).ceil();

    return [
      PanelVidrio(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.m, AgroEspacio.m, AgroEspacio.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ganancia diaria promedio por ${_periodo.singular}', style: t.titleMedium),
            Text('kg/día · cada pesaje comparado con el anterior del mismo animal',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.m),
            GraficaColumnas(
              valores: [for (final p in datos) p.gdpPromedioKgDia],
              etiquetas: etiquetas,
              formatearValor: (v) => formatearNumero(v, decimales: 2),
              tooltip: tooltip,
              descripcion: 'Ganancia diaria promedio por ${_periodo.singular}. '
                  '${_resumenAccesible(datos.map((p) => p.gdpPromedioKgDia).toList(), 'kg por día')}',
            ),
          ],
        ),
      ),
      const SizedBox(height: AgroEspacio.m),
      PanelVidrio(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.m, AgroEspacio.m, AgroEspacio.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Peso promedio por ${_periodo.singular}', style: t.titleMedium),
            Text('kg · promedio de los pesajes del periodo',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.m),
            GraficaLinea(
              puntos: puntosPeso,
              xMin: 0,
              xMax: (datos.length - 1).toDouble(),
              etiquetaX: (x) => etiquetas[x.round()],
              marcasX: [for (var i = datos.length - 1; i >= 0; i -= cadaX) i.toDouble()],
              formatearValor: (v) => formatearNumero(v, decimales: 0),
              tooltip: (i) => tooltip(indicesPeso[i]),
              descripcion: 'Peso promedio por ${_periodo.singular}. '
                  '${_resumenAccesible(datos.map((p) => p.pesoPromedioKg).toList(), 'kilos')}',
            ),
          ],
        ),
      ),
    ];
  }

  /// Vista de tabla: el equivalente accesible de las gráficas, con todos los valores.
  Widget _tabla(List<PeriodoPeso> datos) {
    final t = Theme.of(context).textTheme;
    final numeros = t.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    String o(double? v, String Function(double) f) => v == null ? '—' : f(v);
    return PanelVidrio(
      padding: const EdgeInsets.symmetric(vertical: AgroEspacio.s),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: t.labelLarge,
          columns: const [
            DataColumn(label: Text('Periodo')),
            DataColumn(label: Text('Pesajes'), numeric: true),
            DataColumn(label: Text('Animales'), numeric: true),
            DataColumn(label: Text('Peso prom. (kg)'), numeric: true),
            DataColumn(label: Text('Var. peso'), numeric: true),
            DataColumn(label: Text('GDP (kg/día)'), numeric: true),
            DataColumn(label: Text('Var. GDP'), numeric: true),
          ],
          rows: [
            for (final p in datos.reversed)
              DataRow(cells: [
                DataCell(Text(_capitalizar(etiquetaLarga(_periodo, p.inicio)))),
                DataCell(Text('${p.pesajes}', style: numeros)),
                DataCell(Text('${p.animales}', style: numeros)),
                DataCell(Text(o(p.pesoPromedioKg, formatearNumero), style: numeros)),
                DataCell(Text(o(p.variacionPesoPct, (v) => '${v >= 0 ? '+' : ''}${formatearNumero(v)} %'), style: numeros)),
                DataCell(Text(o(p.gdpPromedioKgDia, _gdp), style: numeros)),
                DataCell(Text(o(p.variacionGdpKgDia, _gdp), style: numeros)),
              ]),
          ],
        ),
      ),
    );
  }

  String _resumenAccesible(List<double?> valores, String unidad) {
    final conDatos = valores.whereType<double>().toList();
    if (conDatos.isEmpty) return 'Sin datos.';
    return 'Último valor ${formatearNumero(conDatos.last, decimales: 2)} $unidad. '
        'Usa las flechas izquierda y derecha para recorrer los periodos, o la vista de tabla.';
  }
}

String _capitalizar(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Indicador con variación contra el periodo anterior.
/// La dirección se marca con icono + signo, no solo con color.
class _TarjetaIndice extends StatelessWidget {
  const _TarjetaIndice({
    required this.etiqueta,
    required this.valor,
    this.periodo,
    this.delta,
    this.deltaTexto,
    this.vs,
    this.nota,
  });

  final String etiqueta;
  final String valor;

  /// Periodo al que corresponde el valor ("Noviembre 2026").
  final String? periodo;
  final double? delta;
  final String? deltaTexto;
  final String? vs;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final sube = (delta ?? 0) > 0;
    final igual = delta == null || delta == 0;
    final colorDelta = igual ? esquema.onSurfaceVariant : (sube ? esquema.primary : esquema.error);
    final icono = igual ? Icons.trending_flat_rounded : (sube ? Icons.trending_up_rounded : Icons.trending_down_rounded);

    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.all(AgroEspacio.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(periodo == null ? etiqueta : '$etiqueta · $periodo',
                style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Text(valor, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: AgroEspacio.xs),
            if (deltaTexto != null)
              Row(
                children: [
                  Icon(icono, size: 18, color: colorDelta, semanticLabel: sube ? 'sube' : (igual ? 'igual' : 'baja')),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: deltaTexto, style: TextStyle(color: colorDelta, fontWeight: FontWeight.w600)),
                        if (vs != null) TextSpan(text: ' $vs', style: TextStyle(color: esquema.onSurfaceVariant)),
                      ]),
                      style: t.bodySmall,
                    ),
                  ),
                ],
              )
            else if (nota != null)
              Text(nota!, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant))
            else if (vs != null)
              Text('Sin datos para comparar $vs', style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
