import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import 'editor_potrero_page.dart';
import 'mapa.dart';
import 'modelos.dart';
import 'potrero_page.dart';

/// Clave de la cola sin conexión para los registros de pastoreo de una finca.
String clavePastoreo(String establecimientoId) => 'pastoreo-$establecimientoId';

/// Potreros de la finca en el mapa, dónde está cada rodeo y las fuentes de agua.
class PotrerosPage extends StatefulWidget {
  const PotrerosPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<PotrerosPage> createState() => _PotrerosPageState();
}

class _PotrerosPageState extends State<PotrerosPage> {
  late Future<PanelPastoreo> _carga = _cargar();
  late final Offline _offline = widget.sesion.offline;
  late final String _clave = clavePastoreo(widget.establecimiento.id);
  int _pendientes = 0;

  String get _ruta => '/api/establecimientos/${widget.establecimiento.id}';

  Future<PanelPastoreo> _cargar() async =>
      PanelPastoreo.desdeJson(await widget.sesion.api.leer('$_ruta/pastoreo') as Map<String, dynamic>);

  @override
  void initState() {
    super.initState();
    _pendientes = _offline.deAnimal(_clave).length;
    _offline.addListener(_alCambiarCola);
  }

  @override
  void dispose() {
    _offline.removeListener(_alCambiarCola);
    super.dispose();
  }

  void _alCambiarCola() {
    final n = _offline.deAnimal(_clave).length;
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

  void _mostrar(PanelPastoreo? p) {
    if (p == null || !mounted) return;
    setState(() {
      _carga = Future.value(p);
    });
  }

  Future<void> _nuevoPotrero(PanelPastoreo panel) async {
    final r = await Navigator.of(context).push(MaterialPageRoute<PanelPastoreo>(
      builder: (_) => EditorPotreroPage(
        api: widget.sesion.api,
        establecimientoId: widget.establecimiento.id,
        panel: panel,
      ),
    ));
    _mostrar(r);
  }

  Future<void> _abrirPotrero(Potrero p) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PotreroPage(sesion: widget.sesion, establecimiento: widget.establecimiento, potreroId: p.id),
    ));
    if (mounted) _recargar();
  }

  Future<void> _mover(PanelPastoreo panel, {GrupoPastoreo? grupo}) async {
    final r = await showModalBottomSheet<PanelPastoreo>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => MoverRodeoSheet(
        api: widget.sesion.api,
        establecimientoId: widget.establecimiento.id,
        panel: panel,
        grupo: grupo,
      ),
    );
    _mostrar(r);
  }

  Future<void> _nuevaFuente(PanelPastoreo panel) async {
    final r = await showModalBottomSheet<PanelPastoreo>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => FuenteAguaSheet(api: widget.sesion.api, establecimientoId: widget.establecimiento.id, panel: panel),
    );
    _mostrar(r);
  }

  Future<void> _abrirFuente(FuenteAgua f) async {
    final r = await showModalBottomSheet<PanelPastoreo>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => FuenteSheet(
        api: widget.sesion.api,
        fuente: f,
        puedeEditar: widget.sesion.perfil!.rol.puedeEscribir,
      ),
    );
    _mostrar(r);
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    return FutureBuilder<PanelPastoreo>(
      future: _carga,
      builder: (context, snap) {
        final panel = snap.data;
        return PantallaHierbas(
          titulo: 'Potreros y agua',
          subtitulo: widget.establecimiento.nombre,
          botonFlotante: panel != null && puedeEscribir
              ? FloatingActionButton.extended(
                  onPressed: () => _nuevoPotrero(panel),
                  icon: const Icon(Icons.add),
                  label: const Text('Nuevo potrero'),
                )
              : null,
          cuerpo: switch (snap) {
            _ when snap.connectionState != ConnectionState.done => const Center(child: CircularProgressIndicator()),
            _ when snap.hasError => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudieron cargar los potreros',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]),
            _ when panel!.potreros.isEmpty => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.fence_rounded,
                  titulo: 'Sin potreros',
                  texto: 'Dibuja cada potrero en el mapa siguiendo la cerca: la superficie se calcula sola. '
                      'Después registras qué rodeo está en cada uno y cuántos días lleva descansando.',
                  accion: puedeEscribir
                      ? FilledButton.tonal(onPressed: () => _nuevoPotrero(panel), child: const Text('Dibujar el primer potrero'))
                      : null,
                ),
              ]),
            _ => RefreshIndicator(
                onRefresh: _recargar,
                child: _Contenido(
                  panel: panel,
                  pendientes: _offline.deAnimal(_clave),
                  alAbrir: _abrirPotrero,
                  alMover: puedeEscribir ? (g) => _mover(panel, grupo: g) : null,
                  alAgregarFuente: puedeEscribir ? () => _nuevaFuente(panel) : null,
                  alTocarFuente: _abrirFuente,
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
    required this.panel,
    required this.pendientes,
    required this.alAbrir,
    required this.alMover,
    required this.alAgregarFuente,
    required this.alTocarFuente,
  });

  final PanelPastoreo panel;
  final List<Pendiente> pendientes;
  final ValueChanged<Potrero> alAbrir;
  final ValueChanged<GrupoPastoreo>? alMover;
  final VoidCallback? alAgregarFuente;
  final ValueChanged<FuenteAgua> alTocarFuente;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final hayMapa = panel.potreros.any((p) => p.tieneMapa) || panel.centro != null;
    const sep = SizedBox(height: AgroEspacio.s);

    Widget titulo(String texto, {Widget? accion}) => Padding(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.xs, AgroEspacio.l, 0, AgroEspacio.s),
          child: Row(children: [
            Expanded(child: Text(texto, style: t.titleMedium)),
            ?accion,
          ]),
        );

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
                  Text(formatearNumero(panel.superficieTotalHa, decimales: 1),
                      style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, height: 1)),
                  const SizedBox(width: AgroEspacio.s),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('ha en ${panel.activos.length} potreros',
                          style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AgroEspacio.m),
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                Etiqueta('${panel.ocupados} ocupados', icono: EstadoPotrero.ocupado.icono),
                Etiqueta('${panel.listos} listos', icono: EstadoPotrero.listo.icono),
                Etiqueta('${panel.enDescanso} en descanso',
                    icono: EstadoPotrero.descanso.icono, color: esquema.onSurfaceVariant),
              ]),
            ],
          ),
        ),
        if (hayMapa) ...[
          const SizedBox(height: AgroEspacio.m),
          MarcoMapa(
            child: MapaPotreros(
              potreros: panel.potreros,
              fuentes: panel.fuentes,
              centro: panel.centro,
              alTocarPotrero: alAbrir,
            ),
          ),
        ],
        if (pendientes.isNotEmpty) ...[
          const SizedBox(height: AgroEspacio.m),
          for (final p in pendientes)
            Padding(
              padding: const EdgeInsets.only(bottom: AgroEspacio.xs),
              child: Row(children: [
                Icon(Icons.schedule_rounded, size: 18, color: esquema.onSurfaceVariant),
                const SizedBox(width: AgroEspacio.s),
                Expanded(child: Text('Por enviar: ${p.descripcion}', style: t.bodySmall)),
              ]),
            ),
        ],
        titulo('Potreros'),
        for (final p in panel.potreros) ...[_FilaPotrero(p, alTocar: () => alAbrir(p)), sep],
        if (panel.rodeos.isNotEmpty) ...[
          titulo('Rodeos'),
          for (final r in panel.rodeos) ...[
            _FilaGrupo(r, potrero: panel.potrero(r.potreroId), alMover: alMover == null ? null : () => alMover!(r)),
            sep,
          ],
        ],
        if (panel.lotes.isNotEmpty) ...[
          titulo('Lotes'),
          for (final l in panel.lotes) ...[
            _FilaGrupo(l, potrero: panel.potrero(l.potreroId), alMover: alMover == null ? null : () => alMover!(l)),
            sep,
          ],
        ],
        titulo('Agua',
            accion: alAgregarFuente == null
                ? null
                : TextButton.icon(
                    onPressed: alAgregarFuente,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Agregar'),
                  )),
        if (panel.fuentes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.xs),
            child: Text('Registra pozos, jagüeyes, lagunas y bebederos para saber dónde hay agua en verano.',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ),
        for (final f in panel.fuentes) ...[
          _FilaFuente(f, potrero: panel.potrero(f.potreroId),
              alTocar: () => alTocarFuente(f)),
          sep,
        ],
      ],
    );
  }
}

class _FilaPotrero extends StatelessWidget {
  const _FilaPotrero(this.p, {required this.alTocar});

  final Potrero p;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final apagado = p.estado == EstadoPotrero.descanso || p.estado == EstadoPotrero.baja;
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(
          children: [
            Icon(p.estado.icono, color: apagado ? esquema.onSurfaceVariant : esquema.primary),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.nombre, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text([if (p.detalle.isNotEmpty) p.detalle, p.situacion].join(' · '),
                      style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  if (p.avisoSuperposicion != null)
                    Row(children: [
                      Icon(Icons.warning_amber_rounded, size: 16, color: esquema.error),
                      const SizedBox(width: AgroEspacio.xs),
                      Expanded(
                        child: Text(p.avisoSuperposicion!,
                            style: t.bodySmall?.copyWith(color: esquema.error), overflow: TextOverflow.ellipsis),
                      ),
                    ]),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            Etiqueta(p.estado.etiqueta, color: apagado ? esquema.onSurfaceVariant : esquema.primary),
          ],
        ),
      ),
    );
  }
}

class _FilaGrupo extends StatelessWidget {
  const _FilaGrupo(this.r, {required this.potrero, required this.alMover});

  final GrupoPastoreo r;
  final Potrero? potrero;
  final VoidCallback? alMover;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final donde = potrero == null
        ? 'Sin potrero asignado'
        : 'En ${potrero!.nombre} desde el ${formatearFecha(r.desde!)}';
    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.s, AgroEspacio.s, AgroEspacio.s),
        child: Row(
          children: [
            Icon(r is LoteUbicacion ? Icons.egg_alt_outlined : Icons.groups_2_outlined, color: esquema.primary),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.nombre, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text('${r.detalle} · $donde',
                      style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (alMover != null)
              TextButton.icon(
                onPressed: alMover,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Mover'),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilaFuente extends StatelessWidget {
  const _FilaFuente(this.f, {required this.potrero, required this.alTocar});

  final FuenteAgua f;
  final Potrero? potrero;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final color = f.estado.problema ? esquema.error : esquema.primary;
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.water_drop_outlined, color: color),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.nombre, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text(
                    [
                      f.tipo.etiqueta,
                      if (potrero != null) potrero!.nombre,
                      if (f.capacidadLitros != null) '${formatearNumero(f.capacidadLitros!, decimales: 0)} L',
                      if (f.estado.problema) 'desde el ${formatearFecha(f.estadoDesde)}',
                    ].join(' · '),
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            Etiqueta(f.estado.etiqueta, color: color),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mover un rodeo
// ---------------------------------------------------------------------------

/// Mueve un rodeo o un lote a otro potrero (o lo saca). Devuelve el panel
/// actualizado, o null si se canceló o quedó en la cola sin señal.
class MoverRodeoSheet extends StatefulWidget {
  const MoverRodeoSheet({
    super.key,
    required this.api,
    required this.establecimientoId,
    required this.panel,
    this.grupo,
    this.destino,
  });

  final ApiClient api;
  final String establecimientoId;
  final PanelPastoreo panel;
  final GrupoPastoreo? grupo;

  /// Potrero de destino ya elegido (al abrir desde la ficha del potrero).
  final Potrero? destino;

  @override
  State<MoverRodeoSheet> createState() => _MoverRodeoSheetState();
}

/// Destino "sacar del potrero" (sin destino).
const _sinDestino = '';

class _MoverRodeoSheetState extends State<MoverRodeoSheet> {
  final String _id = uuidV4();
  final _observacion = TextEditingController();
  late GrupoPastoreo? _rodeo = widget.grupo ??
      (widget.destino == null
          ? null
          : widget.panel.grupos.where((r) => r.potreroId != widget.destino!.id).firstOrNull);
  late String? _destino = widget.destino?.id;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _observacion.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final rodeo = _rodeo;
    if (rodeo == null || _destino == null) {
      setState(() => _error = rodeo == null ? 'Elige el rodeo o el lote' : 'Elige a dónde va');
      return;
    }
    final destino = widget.panel.potrero(_destino == _sinDestino ? null : _destino);
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/pastoreo/movimientos',
        {
          'id': _id,
          if (rodeo is LoteUbicacion) 'loteId': rodeo.id else 'rodeoId': rodeo.id,
          'potreroId': ?destino?.id,
          'fecha': instanteIso(_fecha),
          if (_observacion.text.trim().isNotEmpty) 'observacion': _observacion.text.trim(),
        },
        descripcion: destino == null ? 'Sacar ${rodeo.nombre} del potrero' : 'Mover ${rodeo.nombre} a ${destino.nombre}',
        animalId: clavePastoreo(widget.establecimientoId),
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(PanelPastoreo.desdeJson(respuesta as Map<String, dynamic>));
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
    final esquema = Theme.of(context).colorScheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final actual = widget.panel.potrero(_rodeo?.potreroId);
    // Primero los que están listos para recibir animales.
    final destinos = widget.panel.activos.where((p) => p.id != actual?.id).toList()
      ..sort((a, b) => (a.estado.disponible ? 0 : 1).compareTo(b.estado.disponible ? 0 : 1));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.panel.lotes.isEmpty ? 'Mover rodeo' : 'Mover rodeo o lote', style: t.headlineSmall),
            sep,
            if (widget.panel.grupos.isEmpty)
              const MensajeError('La finca no tiene rodeos ni lotes: créalos desde el hato o los lotes.')
            else
              DropdownButtonFormField<String>(
                initialValue: _rodeo?.id,
                isExpanded: true,
                decoration: InputDecoration(labelText: widget.panel.lotes.isEmpty ? 'Rodeo' : 'Rodeo o lote'),
                items: [
                  for (final r in widget.panel.grupos)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text('${r.nombre} · ${r.detalle}', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() {
                  _rodeo = widget.panel.grupos.firstWhere((r) => r.id == id);
                  if (_destino == _rodeo!.potreroId) _destino = null;
                }),
              ),
            if (actual != null) ...[
              const SizedBox(height: AgroEspacio.s),
              Text('Ahora está en ${actual.nombre} (${actual.situacion.toLowerCase()})',
                  style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            ],
            sep,
            Text('A dónde va', style: t.labelLarge),
            const SizedBox(height: AgroEspacio.s),
            Wrap(
              spacing: AgroEspacio.s,
              runSpacing: AgroEspacio.s,
              children: [
                for (final p in destinos)
                  ChoiceChip(
                    avatar: Icon(p.estado.icono, size: 18),
                    label: Text(p.estado == EstadoPotrero.descanso
                        ? '${p.nombre} · descansa ${p.diasDescanso} de ${p.descansoObjetivoDias} d'
                        : '${p.nombre} · ${p.estado.etiqueta.toLowerCase()}'),
                    selected: _destino == p.id,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _destino = p.id),
                  ),
                if (actual != null)
                  ChoiceChip(
                    avatar: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Sacar, sin potrero'),
                    selected: _destino == _sinDestino,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _destino = _sinDestino),
                  ),
              ],
            ),
            if (widget.panel.potrero(_destino)?.estado == EstadoPotrero.descanso) ...[
              const SizedBox(height: AgroEspacio.s),
              Text('Ese potrero todavía no cumple su descanso: el pasto puede no haberse recuperado.',
                  style: t.bodySmall?.copyWith(color: esquema.error)),
            ],
            sep,
            CampoFecha(etiqueta: 'Fecha del movimiento', valor: _fecha,
                alCambiar: (d) => setState(() => _fecha = d ?? _fecha)),
            sep,
            TextField(
              controller: _observacion,
              decoration: const InputDecoration(labelText: 'Observación (opcional)'),
              textCapitalization: TextCapitalization.sentences,
            ),
            if (_error != null) ...[sep, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            BotonPrincipal(texto: 'Mover', cargando: _enviando, alPresionar: _guardar),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Agua
// ---------------------------------------------------------------------------

class FuenteAguaSheet extends StatefulWidget {
  const FuenteAguaSheet({super.key, required this.api, required this.establecimientoId, required this.panel});

  final ApiClient api;
  final String establecimientoId;
  final PanelPastoreo panel;

  @override
  State<FuenteAguaSheet> createState() => _FuenteAguaSheetState();
}

class _FuenteAguaSheetState extends State<FuenteAguaSheet> {
  final _form = GlobalKey<FormState>();
  final String _id = uuidV4();
  final _nombre = TextEditingController();
  final _capacidad = TextEditingController();
  TipoFuente _tipo = TipoFuente.pozo;
  String? _potrero;
  LatLng? _punto;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    _capacidad.dispose();
    super.dispose();
  }

  void _marcar(LatLng p) => setState(() {
        _punto = p;
        // Si cae dentro de un potrero, se propone ese.
        _potrero ??= widget.panel.activos.where((x) => x.tieneMapa && puntoEnPoligono(p, x.vertices!)).firstOrNull?.id;
      });

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/fuentes-agua',
        {
          'id': _id,
          'nombre': _nombre.text.trim(),
          'tipo': _tipo.codigo,
          'potreroId': ?_potrero,
          'latitud': ?_punto?.latitude,
          'longitud': ?_punto?.longitude,
          'capacidadLitros': ?leerNumero(_capacidad.text)?.round(),
        },
        descripcion: 'Fuente de agua · ${_nombre.text.trim()}',
        animalId: clavePastoreo(widget.establecimientoId),
      );
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(PanelPastoreo.desdeJson(respuesta as Map<String, dynamic>));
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
    final esquema = Theme.of(context).colorScheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final hayMapa = widget.panel.potreros.any((p) => p.tieneMapa) || widget.panel.centro != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Fuente de agua', style: t.headlineSmall),
              sep,
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                for (final tipo in TipoFuente.values)
                  ChoiceChip(
                    label: Text(tipo.etiqueta),
                    selected: _tipo == tipo,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _tipo = tipo),
                  ),
              ]),
              sep,
              TextFormField(
                controller: _nombre,
                decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Ej. Jagüey del medio'),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
              ),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    initialValue: _potrero,
                    key: ValueKey(_potrero),
                    decoration: const InputDecoration(labelText: 'Potrero (opcional)'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Ninguno')),
                      for (final p in widget.panel.activos) DropdownMenuItem(value: p.id, child: Text(p.nombre)),
                    ],
                    onChanged: (v) => setState(() => _potrero = v),
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _capacidad,
                    decoration: const InputDecoration(labelText: 'Capacidad (opcional)', suffixText: 'L'),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return (n == null || n <= 0) ? 'No válida' : null;
                    },
                  ),
                ),
              ]),
              if (hayMapa) ...[
                sep,
                Text(_punto == null ? 'Toca el mapa para marcar dónde está (opcional)' : 'Ubicación marcada',
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
                const SizedBox(height: AgroEspacio.s),
                MarcoMapa(
                  alto: 220,
                  child: MapaPotreros(
                    potreros: widget.panel.potreros,
                    fuentes: widget.panel.fuentes,
                    centro: widget.panel.centro,
                    alTocar: _marcar,
                    capasExtra: [
                      if (_punto != null)
                        MarkerLayer(markers: [
                          Marker(
                            point: _punto!,
                            width: 32,
                            height: 32,
                            child: Icon(Icons.water_drop_rounded, color: esquema.primary, size: 28),
                          ),
                        ]),
                    ],
                  ),
                ),
              ],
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

// ---------------------------------------------------------------------------
// Fuente de agua: historial y cambio de estado
// ---------------------------------------------------------------------------

/// Historial de una fuente (cuántos días estuvo seca en el año) y, con permiso
/// de escritura, el cambio de estado (se secó, bajó el nivel, se dañó la bomba).
/// El cambio exige conexión. Devuelve el panel actualizado o null.
class FuenteSheet extends StatefulWidget {
  const FuenteSheet({super.key, required this.api, required this.fuente, required this.puedeEditar});

  final ApiClient api;
  final FuenteAgua fuente;
  final bool puedeEditar;

  @override
  State<FuenteSheet> createState() => _FuenteSheetState();
}

class _FuenteSheetState extends State<FuenteSheet> {
  late final Future<HistorialFuente> _historial = widget.api
      .leer('/api/fuentes-agua/${widget.fuente.id}/historial')
      .then((j) => HistorialFuente.desdeJson(j as Map<String, dynamic>));
  late EstadoFuente _estado = widget.fuente.estado;
  late final _nota = TextEditingController(text: widget.fuente.observacion ?? '');
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.put('/api/fuentes-agua/${widget.fuente.id}/estado', {
        'estado': _estado.codigo,
        if (_estado != widget.fuente.estado) 'fecha': instanteIso(_fecha),
        if (_nota.text.trim().isNotEmpty) 'observacion': _nota.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(PanelPastoreo.desdeJson(r as Map<String, dynamic>));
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
    final f = widget.fuente;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(f.nombre, style: t.headlineSmall),
            Text('${f.tipo.etiqueta} · ${f.estado.etiqueta.toLowerCase()} desde el ${formatearFecha(f.estadoDesde)}',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            if (widget.puedeEditar) ...[
              sep,
              Text('Estado', style: t.labelLarge),
              const SizedBox(height: AgroEspacio.s),
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                for (final e in EstadoFuente.values)
                  ChoiceChip(
                    label: Text(e.etiqueta),
                    selected: _estado == e,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _estado = e),
                  ),
              ]),
              if (_estado != f.estado) ...[
                sep,
                CampoFecha(etiqueta: 'Desde cuándo', valor: _fecha,
                    alCambiar: (d) => setState(() => _fecha = d ?? _fecha)),
              ],
              sep,
              TextField(
                controller: _nota,
                decoration: const InputDecoration(labelText: 'Nota (opcional)'),
                textCapitalization: TextCapitalization.sentences,
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              sep,
              BotonPrincipal(texto: 'Guardar', cargando: _enviando, alPresionar: _guardar),
            ],
            const SizedBox(height: AgroEspacio.l),
            Text('Historial', style: t.titleMedium),
            const SizedBox(height: AgroEspacio.s),
            FutureBuilder<HistorialFuente>(
              future: _historial,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(AgroEspacio.m),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.hasError) {
                  return Text(
                      snap.error is ApiException ? (snap.error as ApiException).mensaje : 'No se pudo cargar',
                      style: t.bodySmall?.copyWith(color: esquema.error));
                }
                final h = snap.data!;
                final problemas = [
                  for (final e in EstadoFuente.values)
                    if (e.problema && (h.diasUltimoAnio[e] ?? 0) > 0) '${e.etiqueta.toLowerCase()} ${h.diasUltimoAnio[e]} días',
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      problemas.isEmpty
                          ? 'En el último año estuvo operativa todo el tiempo registrado.'
                          : 'En el último año: ${problemas.join(', ')}.',
                      style: t.bodyMedium,
                    ),
                    const SizedBox(height: AgroEspacio.s),
                    for (final tramo in h.tramos)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(Icons.water_drop_outlined,
                            color: tramo.estado.problema ? esquema.error : esquema.primary),
                        title: Text(tramo.estado.etiqueta),
                        subtitle: Text([
                          tramo.hasta == null
                              ? 'Desde el ${formatearFecha(tramo.desde)}'
                              : '${formatearFecha(tramo.desde)} – ${formatearFecha(tramo.hasta!)}',
                          '${tramo.dias} ${tramo.dias == 1 ? 'día' : 'días'}',
                          ?tramo.observacion,
                        ].join(' · ')),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
