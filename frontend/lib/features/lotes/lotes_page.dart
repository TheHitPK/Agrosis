import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../establecimientos/establecimiento.dart';
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart' show instanteIso;
import 'lote_page.dart';
import 'modelos.dart';

/// Lotes y parvadas de la finca: cerdos de levante/engorde, aves y patos.
class LotesPage extends StatefulWidget {
  const LotesPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<LotesPage> createState() => _LotesPageState();
}

class _LotesPageState extends State<LotesPage> {
  bool _cerrados = false;
  late Future<List<Lote>> _carga = _cargar();

  Future<List<Lote>> _cargar() async {
    final r = await widget.sesion.api.leer(
        '/api/establecimientos/${widget.establecimiento.id}/lotes?incluirCerrados=$_cerrados') as List<dynamic>;
    return [for (final x in r) Lote.desdeJson(x as Map<String, dynamic>)];
  }

  Future<void> _recargar() async {
    final f = _cargar();
    setState(() {
      _carga = f;
    });
    await f.catchError((_) => <Lote>[]);
  }

  Future<void> _nuevo() async {
    final creado = await showModalBottomSheet<LoteDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => NuevoLoteSheet(api: widget.sesion.api, establecimientoId: widget.establecimiento.id),
    );
    if (!mounted) return;
    _recargar();
    if (creado != null) _abrir(creado.lote.id);
  }

  Future<void> _abrir(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => LotePage(sesion: widget.sesion, loteId: id),
    ));
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    return PantallaHierbas(
      titulo: 'Lotes',
      subtitulo: widget.establecimiento.nombre,
      acciones: [
        IconButton(
          tooltip: _cerrados ? 'Ocultar lotes cerrados' : 'Mostrar lotes cerrados',
          isSelected: _cerrados,
          icon: const Icon(Icons.history_toggle_off_rounded),
          selectedIcon: const Icon(Icons.history_rounded),
          onPressed: () {
            setState(() => _cerrados = !_cerrados);
            _recargar();
          },
        ),
      ],
      botonFlotante: puedeEscribir
          ? FloatingActionButton.extended(onPressed: _nuevo, icon: const Icon(Icons.add), label: const Text('Nuevo lote'))
          : null,
      cuerpo: RefreshIndicator(
        onRefresh: _recargar,
        child: FutureBuilder<List<Lote>>(
          future: _carga,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudieron cargar los lotes',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]);
            }
            final lotes = snap.data!;
            if (lotes.isEmpty) {
              return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.egg_outlined,
                  titulo: _cerrados ? 'Sin lotes registrados' : 'Sin lotes activos',
                  texto: 'Los pollos, gallinas, patos y cerdos de engorde se llevan por lote: '
                      'entran juntos y registras la mortalidad, el alimento, las pesadas y los huevos del grupo.',
                  accion: puedeEscribir
                      ? FilledButton.tonal(onPressed: _nuevo, child: const Text('Registrar el primer lote'))
                      : null,
                ),
              ]);
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
              itemCount: lotes.length,
              separatorBuilder: (_, _) => const SizedBox(height: AgroEspacio.s),
              itemBuilder: (_, i) => _FilaLote(lotes[i], alTocar: () => _abrir(lotes[i].id)),
            );
          },
        ),
      ),
    );
  }
}

class _FilaLote extends StatelessWidget {
  const _FilaLote(this.l, {required this.alTocar});

  final Lote l;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(
          children: [
            Icon(l.especieId == especiePorcino ? Icons.savings_outlined : Icons.egg_outlined, color: esquema.primary),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.codigo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text('${l.detalle} · ${formatearEdadDias(l.edadDias)}',
                      style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            if (!l.activo)
              Etiqueta('Cerrado', color: esquema.onSurfaceVariant)
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${formatearEntero(l.cantidadActual)} ${l.animales}', style: t.titleSmall),
                  if (l.enRetiro)
                    Text('En retiro', style: t.labelSmall?.copyWith(color: esquema.error))
                  else if (l.mortalidadPct != null && l.mortalidadPct! > 0)
                    Text('Mortalidad ${formatearNumero(l.mortalidadPct!)} %',
                        style: t.labelSmall?.copyWith(color: esquema.onSurfaceVariant)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Alta de un lote. Devuelve el lote creado, o null si se canceló o quedó en cola.
class NuevoLoteSheet extends StatefulWidget {
  const NuevoLoteSheet({super.key, required this.api, required this.establecimientoId, this.especieId});

  final ApiClient api;
  final String establecimientoId;

  /// Ya elegida en "Agregar": no se vuelve a preguntar.
  final int? especieId;

  @override
  State<NuevoLoteSheet> createState() => _NuevoLoteSheetState();
}

class _NuevoLoteSheetState extends State<NuevoLoteSheet> {
  final _form = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _ubicacion = TextEditingController();
  final _cantidad = TextEditingController();
  final _edad = TextEditingController();
  final _peso = TextEditingController();
  final _machos = TextEditingController();
  final String _id = uuidV4();

  List<({int id, String nombre})>? _especies;
  int? _especie;
  PropositoLote? _proposito;
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.especieId != null) {
      _especie = widget.especieId;
      _proposito = PropositoLote.para(_especie!).first;
    } else {
      _cargarEspecies();
    }
  }

  @override
  void dispose() {
    for (final c in [_codigo, _ubicacion, _cantidad, _edad, _peso, _machos]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarEspecies() async {
    try {
      final r = await widget.api.leer('/api/especies') as List<dynamic>;
      if (!mounted) return;
      setState(() => _especies = [
            for (final e in r.cast<Map<String, dynamic>>())
              if (e['manejoLote'] == true) (id: (e['id'] as num).toInt(), nombre: e['nombre'] as String),
          ]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  void _elegirEspecie(int id) => setState(() {
        _especie = id;
        _proposito = PropositoLote.para(id).first;
      });

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_especie == null) {
      setState(() => _error = 'Elige la especie');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    final cantidad = leerNumero(_cantidad.text)!.round();
    try {
      final r = await widget.api.enviarConCola(
        '/api/establecimientos/${widget.establecimientoId}/lotes',
        {
          'id': _id,
          'codigo': _codigo.text.trim(),
          'especieId': _especie,
          'proposito': _proposito!.codigo,
          if (_ubicacion.text.trim().isNotEmpty) 'ubicacion': _ubicacion.text.trim(),
          'fechaIngreso': instanteIso(_fecha),
          'edadIngresoDias': ?leerNumero(_edad.text)?.round(),
          'cantidad': cantidad,
          'pesoPromedioKg': ?leerNumero(_peso.text),
          if (_proposito!.conGallos) 'machos': ?leerNumero(_machos.text)?.round(),
        },
        descripcion: 'Nuevo lote · ${_codigo.text.trim()} · ${formatearEntero(cantidad)} ${nombreAnimales(_especie!)}',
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final porcino = _especie == especiePorcino;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.especieId == null ? 'Nuevo lote' : 'Nuevo lote de ${nombreAnimales(_especie!)}',
                  style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.l),
              if (widget.especieId != null)
                const SizedBox.shrink()
              else if (_especies == null && _error == null)
                const LinearProgressIndicator()
              else if (_especies != null)
                Wrap(
                  spacing: AgroEspacio.s,
                  runSpacing: AgroEspacio.s,
                  children: [
                    for (final e in _especies!)
                      ChoiceChip(
                        label: Text(e.nombre),
                        selected: _especie == e.id,
                        showCheckmark: false,
                        onSelected: (_) => _elegirEspecie(e.id),
                      ),
                  ],
                ),
              if (_especie != null) ...[
                sep,
                Wrap(
                  spacing: AgroEspacio.s,
                  runSpacing: AgroEspacio.s,
                  children: [
                    for (final p in PropositoLote.para(_especie!))
                      ChoiceChip(
                        label: Text(p.etiqueta),
                        selected: _proposito == p,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _proposito = p),
                      ),
                  ],
                ),
                if (_proposito!.conGallos) ...[
                  const SizedBox(height: AgroEspacio.xs),
                  Text(
                    _proposito == PropositoLote.patio
                        ? 'Gallinas criollas con su gallo: huevos, crías con la clueca y venta'
                        : 'Gallos y gallinas que dan huevo fértil para incubar',
                    style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
              sep,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _codigo,
                      decoration: const InputDecoration(labelText: 'Código del lote', hintText: 'Ej. G1-L14'),
                      textCapitalization: TextCapitalization.characters,
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _ubicacion,
                      decoration: InputDecoration(labelText: porcino ? 'Corral (opcional)' : 'Galpón (opcional)'),
                      textCapitalization: TextCapitalization.sentences,
                    ),
                  ),
                ],
              ),
              sep,
              CampoFecha(etiqueta: 'Fecha de ingreso', valor: _fecha, alCambiar: (d) => setState(() => _fecha = d ?? _fecha)),
              sep,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _cantidad,
                      decoration: InputDecoration(labelText: 'Cantidad', suffixText: porcino ? 'cerdos' : 'aves'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final n = leerNumero(v ?? '');
                        return (n == null || n < 1 || n != n.roundToDouble()) ? 'Indica cuántos entran' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _edad,
                      decoration: const InputDecoration(labelText: 'Edad al ingresar', suffixText: 'días'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = leerNumero(v);
                        return (n == null || n < 0 || n > 3650) ? 'No válida' : null;
                      },
                    ),
                  ),
                ],
              ),
              if (_proposito?.conGallos ?? false) ...[
                sep,
                TextFormField(
                  controller: _machos,
                  decoration: const InputDecoration(
                    labelText: 'De ellos, gallos',
                    helperText: 'Lo usual: 1 gallo por cada 8 a 12 gallinas',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = leerNumero(v);
                    final total = leerNumero(_cantidad.text) ?? 0;
                    return (n == null || n < 0 || n != n.roundToDouble() || n > total)
                        ? 'No pueden ser más que la cantidad'
                        : null;
                  },
                ),
              ],
              sep,
              TextFormField(
                controller: _peso,
                decoration: InputDecoration(
                  labelText: 'Peso promedio al ingresar (opcional)',
                  suffixText: 'kg',
                  helperText: porcino ? 'Por animal' : 'Por ave: 0,045 para pollitos de 45 g',
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  final n = leerNumero(v);
                  return (n == null || n <= 0 || n > 400) ? 'Peso por animal no válido' : null;
                },
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Crear lote', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }
}
