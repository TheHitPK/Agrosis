import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../activos/activos_page.dart';
import '../economia/rentabilidad_page.dart';
import '../establecimientos/establecimiento.dart';
import '../identificacion/foto_animal.dart';
import '../identificacion/qr_animal.dart';
import '../lotes/lotes_page.dart';
import '../potreros/potreros_page.dart';
import '../sanidad/sanidad_page.dart';
import 'animal_page.dart';
import 'indicadores_peso_page.dart';
import 'modelos.dart';
import 'nuevo_animal_sheet.dart';
import 'traslado_page.dart';
import 'venta_varios_page.dart';

/// Detalle de un establecimiento: resumen del hato y lista de animales.
class EstablecimientoPage extends StatefulWidget {
  const EstablecimientoPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<EstablecimientoPage> createState() => _EstablecimientoPageState();
}

class _EstablecimientoPageState extends State<EstablecimientoPage> {
  late Future<List<Animal>> _carga = _cargar();
  final _busqueda = TextEditingController();
  String _texto = '';
  String? _categoria;
  bool _incluirBajas = false;

  /// Animales elegidos para vender o trasladar juntos; null = no se está eligiendo.
  Set<String>? _seleccion;
  List<Animal> _ultimos = const [];

  String get _ruta => '/api/establecimientos/${widget.establecimiento.id}';

  Offline get _offline => widget.sesion.offline;

  /// Altas hechas sin señal que todavía están en el teléfono (o que el servidor rechazó).
  List<Pendiente> get _altasPendientes => _offline.cola.where((p) => p.ruta == '$_ruta/animales').toList();
  int _altasEnCola = 0;

  @override
  void initState() {
    super.initState();
    _altasEnCola = _altasPendientes.where((p) => !p.rechazado).length;
    _offline.addListener(_alCambiarCola);
  }

  /// Cuando se envía un alta que estaba en cola, el animal ya está en el servidor: se recarga la lista.
  void _alCambiarCola() {
    final ahora = _altasPendientes.where((p) => !p.rechazado).length;
    final seEnvio = ahora < _altasEnCola;
    setState(() => _altasEnCola = ahora);
    if (seEnvio) _recargar();
  }

  Future<List<Animal>> _cargar() async {
    final datos = await widget.sesion.api.leer('$_ruta/animales?incluirBajas=$_incluirBajas') as List<dynamic>;
    final lista = datos.map((a) => Animal.desdeJson(a as Map<String, dynamic>)).toList();
    _ultimos = lista;
    return lista;
  }

  void _alternar(Animal a) {
    if (a.estado != EstadoAnimal.activo) return;
    setState(() => _seleccion!.contains(a.id) ? _seleccion!.remove(a.id) : _seleccion!.add(a.id));
  }

  List<AnimalRef> get _elegidos => [
        for (final a in _ultimos)
          if (_seleccion?.contains(a.id) ?? false) AnimalRef(a.id, a.identificacion, a.nombre),
      ];

  Future<void> _accionVarios(Widget Function(List<AnimalRef>) pantalla, String hecho) async {
    final elegidos = _elegidos;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => pantalla(elegidos)));
    if (ok != true || !mounted) return;
    setState(() => _seleccion = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hecho)));
    _recargar();
  }

  Widget? _botonesSeleccion() {
    final n = _seleccion!.length;
    final api = widget.sesion.api;
    final finca = widget.establecimiento.id;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      FloatingActionButton.extended(
        heroTag: 'trasladar',
        onPressed: n == 0
            ? null
            : () => _accionVarios(
                (a) => TrasladoPage(api: api, establecimientoId: finca, animales: a), 'Traslado registrado'),
        icon: const Icon(Icons.local_shipping_outlined),
        label: Text('Trasladar ($n)'),
      ),
      const SizedBox(width: AgroEspacio.s),
      FloatingActionButton.extended(
        heroTag: 'vender',
        onPressed: n == 0
            ? null
            : () => _accionVarios(
                (a) => VentaVariosPage(api: api, establecimientoId: finca, animales: a), 'Venta registrada'),
        icon: const Icon(Icons.sell_outlined),
        label: Text('Vender ($n)'),
      ),
    ]);
  }

  Future<void> _recargar() async {
    final f = _cargar();
    setState(() {
      _carga = f;
    });
    await f.catchError((_) => <Animal>[]);
  }

  @override
  void dispose() {
    _offline.removeListener(_alCambiarCola);
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _nuevo() async {
    final creado = await mostrarNuevoAnimal(
      context,
      api: widget.sesion.api,
      establecimientoId: widget.establecimiento.id,
      puedeCrearRodeos: widget.sesion.perfil!.rol.gestionaEstablecimientos,
    );
    if (creado == null || !mounted) return;
    _recargar();
    _abrir(creado.animal.id);
  }

  Future<void> _abrir(String animalId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AnimalPage(sesion: widget.sesion, animalId: animalId, establecimiento: widget.establecimiento),
    ));
    if (mounted) _recargar(); // los eventos registrados cambian peso, categoría, etc.
  }

  Future<void> _abrirSanidad() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SanidadPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
    ));
    if (mounted) _recargar(); // una aplicación masiva cambia los retiros de la lista
  }

  void _abrirIndices() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => IndicadoresPesoPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
    ));
  }

  List<Animal> _filtrar(List<Animal> todos) {
    final q = _texto.trim().toLowerCase();
    return todos.where((a) {
      if (_categoria != null && a.categoria != _categoria) return false;
      if (q.isEmpty) return true;
      return a.identificacion.toLowerCase().contains(q) || (a.nombre?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    final eligiendo = _seleccion != null;
    return PantallaHierbas(
      titulo: widget.establecimiento.nombre,
      subtitulo: eligiendo
          ? 'Toca los animales para elegirlos · ${_seleccion!.length} elegidos'
          : widget.establecimiento.ubicacionTexto,
      acciones: [
        if (puedeEscribir)
          IconButton(
            tooltip: eligiendo ? 'Terminar de elegir' : 'Elegir varios para vender o trasladar',
            isSelected: eligiendo,
            icon: const Icon(Icons.checklist_rounded),
            selectedIcon: const Icon(Icons.close_rounded),
            onPressed: () => setState(() => _seleccion = eligiendo ? null : <String>{}),
          ),
        IconButton(
          tooltip: 'Escanear arete (QR)',
          icon: const Icon(Icons.qr_code_scanner_rounded),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => EscanerQrPage(sesion: widget.sesion),
          )),
        ),
        IconButton(
          tooltip: 'Imprimir etiquetas QR',
          icon: const Icon(Icons.print_outlined),
          onPressed: () => imprimirHojaEtiquetas(context, api: widget.sesion.api, finca: widget.establecimiento),
        ),
        IconButton(
          tooltip: 'Potreros y agua',
          icon: const Icon(Icons.fence_rounded),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PotrerosPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
          )),
        ),
        IconButton(
          tooltip: 'Maquinaria, equipos y alquileres',
          icon: const Icon(Icons.agriculture_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ActivosPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
          )),
        ),
        IconButton(
          tooltip: 'Lotes: aves, patos y cerdos de engorde',
          icon: const Icon(Icons.egg_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => LotesPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
          )),
        ),
        IconButton(
          tooltip: 'Sanidad: dosis pendientes, retiros y botiquín',
          icon: const Icon(Icons.health_and_safety_outlined),
          onPressed: _abrirSanidad,
        ),
        if (widget.sesion.perfil!.rol.gestionaEstablecimientos)
          IconButton(
            tooltip: 'Costo y ganancia del hato',
            icon: const Icon(Icons.payments_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RentabilidadPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
            )),
          ),
        IconButton(
          tooltip: 'Índices de peso',
          icon: const Icon(Icons.insights_rounded),
          onPressed: _abrirIndices,
        ),
        IconButton(
          tooltip: _incluirBajas ? 'Ocultar vendidos y muertos' : 'Mostrar vendidos y muertos',
          isSelected: _incluirBajas,
          icon: const Icon(Icons.history_toggle_off_rounded),
          selectedIcon: const Icon(Icons.history_rounded),
          onPressed: () {
            setState(() => _incluirBajas = !_incluirBajas);
            _recargar();
          },
        ),
      ],
      botonFlotante: eligiendo
          ? _botonesSeleccion()
          : puedeEscribir
          ? FloatingActionButton.extended(
              onPressed: _nuevo,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo animal'),
            )
          : null,
      cuerpo: RefreshIndicator(
        onRefresh: _recargar,
        child: FutureBuilder<List<Animal>>(
          future: _carga,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudieron cargar los animales',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]);
            }
            final todos = snap.data!;
            final pendientes = _altasPendientes;
            if (todos.isEmpty && pendientes.isEmpty) {
              return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.pets_outlined,
                  titulo: _incluirBajas ? 'Sin animales registrados' : 'Sin animales activos',
                  texto: puedeEscribir
                      ? 'Carga tu inventario inicial: identificación, sexo, raza y peso. Después registras pesadas, servicios y partos.'
                      : 'Todavía no hay animales en este establecimiento.',
                  accion: puedeEscribir
                      ? FilledButton.tonal(onPressed: _nuevo, child: const Text('Registrar el primero'))
                      : null,
                ),
              ]);
            }
            final visibles = _filtrar(todos);
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 0),
                  sliver: SliverToBoxAdapter(
                    child: _Resumen(
                      animales: todos,
                      categoria: _categoria,
                      alElegirCategoria: (c) => setState(() => _categoria = c),
                      alVerIndices: _abrirIndices,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, AgroEspacio.s),
                  sliver: SliverToBoxAdapter(
                    child: TextField(
                      controller: _busqueda,
                      onChanged: (v) => setState(() => _texto = v),
                      decoration: InputDecoration(
                        hintText: 'Buscar por identificación o nombre',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _texto.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Limpiar búsqueda',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => setState(() {
                                  _busqueda.clear();
                                  _texto = '';
                                }),
                              ),
                      ),
                    ),
                  ),
                ),
                if (pendientes.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.xs, AgroEspacio.l, AgroEspacio.s),
                    sliver: SliverList.separated(
                      itemCount: pendientes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: AgroEspacio.s),
                      itemBuilder: (_, i) => _FilaPendiente(
                        pendientes[i],
                        // Sin enviar se abre la ficha local (armada con el alta) para seguir registrando.
                        alTocar: pendientes[i].rechazado ? null : () => _abrir(pendientes[i].cuerpo['id'] as String),
                      ),
                    ),
                  ),
                if (visibles.isEmpty && todos.isNotEmpty)
                  const SliverPadding(
                    padding: EdgeInsets.all(AgroEspacio.xl),
                    sliver: SliverToBoxAdapter(child: Center(child: Text('Ningún animal coincide con el filtro.'))),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.xs, AgroEspacio.l, 112),
                    sliver: SliverList.separated(
                      itemCount: visibles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: AgroEspacio.s),
                      itemBuilder: (_, i) => _FilaAnimal(
                        visibles[i],
                        api: widget.sesion.api,
                        elegido: eligiendo && visibles[i].estado == EstadoAnimal.activo
                            ? _seleccion!.contains(visibles[i].id)
                            : null,
                        alTocar: eligiendo ? () => _alternar(visibles[i]) : () => _abrir(visibles[i].id),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Totales del hato. Las categorías funcionan como filtro.
class _Resumen extends StatelessWidget {
  const _Resumen({
    required this.animales,
    required this.categoria,
    required this.alElegirCategoria,
    required this.alVerIndices,
  });

  final List<Animal> animales;
  final String? categoria;
  final ValueChanged<String?> alElegirCategoria;
  final VoidCallback alVerIndices;

  static const _orden = ['Vaca', 'Novilla', 'Mauta', 'Becerra', 'Toro', 'Novillo', 'Maute', 'Becerro'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final activos = animales.where((a) => a.estado == EstadoAnimal.activo).toList();
    final porCategoria = <String, int>{};
    for (final a in activos) {
      if (a.categoria != null) porCategoria.update(a.categoria!, (n) => n + 1, ifAbsent: () => 1);
    }
    final categorias = porCategoria.keys.toList()
      ..sort((a, b) => _orden.indexOf(a).compareTo(_orden.indexOf(b)));
    final prenadas = activos.where((a) => a.estadoReproductivo == EstadoReproductivo.prenada).length;

    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.l - 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${activos.length}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, height: 1)),
              const SizedBox(width: AgroEspacio.s),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(activos.length == 1 ? 'animal activo' : 'animales activos',
                    style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
              ),
              const Spacer(),
              if (prenadas > 0) Etiqueta('$prenadas preñadas', icono: Icons.favorite_rounded),
            ],
          ),
          if (categorias.isNotEmpty) ...[
            const SizedBox(height: AgroEspacio.m),
            Wrap(
              spacing: AgroEspacio.s,
              runSpacing: AgroEspacio.s,
              children: [
                for (final c in categorias)
                  FilterChip(
                    label: Text('$c ${porCategoria[c]}'),
                    selected: categoria == c,
                    showCheckmark: false,
                    onSelected: (sel) => alElegirCategoria(sel ? c : null),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AgroEspacio.s),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.s)),
              onPressed: alVerIndices,
              icon: const Icon(Icons.insights_rounded, size: 18),
              label: const Text('Ver índices de peso por semana, mes y año'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Alta hecha sin señal: está en el teléfono hasta que se envíe.
class _FilaPendiente extends StatelessWidget {
  const _FilaPendiente(this.p, {this.alTocar});

  final Pendiente p;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final c = p.cuerpo;
    final nombre = c['nombre'] as String?;
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Icon(p.rechazado ? Icons.error_outline_rounded : Icons.cloud_upload_outlined,
                color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
          ),
          const SizedBox(width: AgroEspacio.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nombre == null ? '${c['identificacion']}' : '${c['identificacion']} · $nombre',
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              Text(
                p.rechazado ? 'No se pudo registrar: ${p.error}' : 'Alta pendiente: se envía cuando haya señal',
                style: t.bodySmall?.copyWith(color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _FilaAnimal extends StatelessWidget {
  const _FilaAnimal(this.a, {required this.api, required this.alTocar, this.elegido});

  final Animal a;
  final ApiClient api;
  final VoidCallback alTocar;

  /// Al elegir varios: si está elegido (null = no se está eligiendo o no se puede elegir).
  final bool? elegido;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final baja = a.estado != EstadoAnimal.activo;
    final detalle = [
      a.categoria,
      a.raza?.nombre,
      if (a.edadMeses != null) formatearEdad(a.edadMeses!),
    ].whereType<String>().join(' · ');

    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(
          children: [
            if (elegido != null)
              Checkbox(
                value: elegido,
                semanticLabel: 'Elegir ${a.identificacion}',
                onChanged: (_) => alTocar(),
              ),
            FotoAnimal(api: api, animal: a, tamano: 44),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  if (detalle.isNotEmpty)
                    Text(detalle, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                        overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            if (baja)
              Etiqueta(a.estado.etiqueta, color: esquema.onSurfaceVariant)
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (a.pesoActualKg != null)
                    Text('${formatearNumero(a.pesoActualKg!)} kg', style: t.titleSmall),
                  if (a.estadoReproductivo == EstadoReproductivo.prenada)
                    Text('Preñada', style: t.labelSmall?.copyWith(color: esquema.primary)),
                  if (a.retiroCarneHasta != null)
                    Text('En retiro', style: t.labelSmall?.copyWith(color: esquema.error)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
