import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import 'activo_page.dart';
import 'alquiler_page.dart';
import '../produccion/modelos.dart' show fechaIso;
import 'modelos.dart';

/// Maquinaria y equipos de la finca y, para ADMIN/GERENTE, los alquileres.
class ActivosPage extends StatefulWidget {
  const ActivosPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<ActivosPage> createState() => _ActivosPageState();
}

class _ActivosPageState extends State<ActivosPage> {
  bool _alquileres = false;
  late Future<PanelActivos> _activos = _cargarActivos();
  Future<PanelAlquileres>? _panelAlquileres;

  bool get _gestion => widget.sesion.perfil!.rol.gestionaEstablecimientos;
  String get _base => '/api/establecimientos/${widget.establecimiento.id}';

  Future<PanelActivos> _cargarActivos() async =>
      PanelActivos.desdeJson(await widget.sesion.api.leer('$_base/activos') as Map<String, dynamic>);

  Future<PanelAlquileres> _cargarAlquileres() async =>
      PanelAlquileres.desdeJson(await widget.sesion.api.get('$_base/alquileres') as Map<String, dynamic>);

  Future<void> _recargar() async {
    if (_alquileres) {
      final f = _cargarAlquileres();
      setState(() {
        _panelAlquileres = f;
      });
      await f.then((_) {}, onError: (_) {});
    } else {
      final f = _cargarActivos();
      setState(() {
        _activos = f;
      });
      await f.then((_) {}, onError: (_) {});
    }
  }

  void _cambiar(bool alquileres) {
    setState(() {
      _alquileres = alquileres;
      if (alquileres) _panelAlquileres ??= _cargarAlquileres();
    });
  }

  Future<void> _nuevoActivo() async {
    final panel = await showModalBottomSheet<PanelActivos>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => ActivoSheet(api: widget.sesion.api, establecimientoId: widget.establecimiento.id),
    );
    if (panel != null && mounted) {
      setState(() {
        _activos = Future.value(panel);
      });
    }
  }

  Future<void> _nuevoAlquiler() async {
    final creado = await showModalBottomSheet<AlquilerDetalle>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => NuevoAlquilerSheet(api: widget.sesion.api, establecimientoId: widget.establecimiento.id),
    );
    if (creado == null || !mounted) return;
    await _abrirAlquiler(creado.alquiler.id);
  }

  Future<void> _abrirActivo(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ActivoPage(sesion: widget.sesion, activoId: id),
    ));
    if (mounted) _recargar();
  }

  Future<void> _abrirAlquiler(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AlquilerPage(sesion: widget.sesion, alquilerId: id),
    ));
    if (mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    final boton = !_gestion
        ? null
        : _alquileres
            ? FloatingActionButton.extended(
                onPressed: _nuevoAlquiler, icon: const Icon(Icons.add), label: const Text('Nuevo alquiler'))
            : FloatingActionButton.extended(
                onPressed: _nuevoActivo, icon: const Icon(Icons.add), label: const Text('Nuevo activo'));
    return PantallaHierbas(
      titulo: _alquileres ? 'Alquileres' : 'Maquinaria y equipos',
      subtitulo: widget.establecimiento.nombre,
      botonFlotante: boton,
      cuerpo: Column(
        children: [
          if (_gestion)
            Padding(
              padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 0),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Maquinaria'), icon: Icon(Icons.agriculture_outlined)),
                  ButtonSegment(value: true, label: Text('Alquileres'), icon: Icon(Icons.handshake_outlined)),
                ],
                selected: {_alquileres},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _cambiar(s.first),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _recargar,
              child: _alquileres ? _listaAlquileres() : _listaActivos(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _error(String titulo, Object? e) => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
        PanelEstado(
          icono: Icons.cloud_off_outlined,
          titulo: titulo,
          texto: e is ApiException ? e.mensaje : '$e',
          accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
        ),
      ]);

  Widget _listaActivos() {
    return FutureBuilder<PanelActivos>(
      future: _activos,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return _error('No se pudo cargar la maquinaria', snap.error);
        final p = snap.data!;
        if (p.activos.isEmpty) {
          return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
            PanelEstado(
              icono: Icons.agriculture_outlined,
              titulo: 'Sin maquinaria registrada',
              texto: 'Registra tractores, vehículos, bombas y plantas eléctricas para llevar las horas, '
                  'el combustible y los servicios, y saber cuándo toca el próximo.',
              accion: _gestion
                  ? FilledButton.tonal(onPressed: _nuevoActivo, child: const Text('Registrar el primero'))
                  : null,
            ),
          ]);
        }
        final esquema = Theme.of(context).colorScheme;
        final operativos = p.activos.where((a) => a.activo && a.estado == EstadoActivo.operativo).length;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
          children: [
            PanelVidrio(
              padding: const EdgeInsets.all(AgroEspacio.m),
              child: Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                Etiqueta('$operativos operativos', icono: Icons.check_circle_outline),
                if (p.enReparacion > 0)
                  Etiqueta('${p.enReparacion} en reparación', icono: Icons.report_problem_outlined, color: esquema.error),
                if (p.servicioVencido > 0)
                  Etiqueta('${p.servicioVencido} con servicio vencido', icono: Icons.build_outlined, color: esquema.error),
                if (p.servicioPronto > 0)
                  Etiqueta('${p.servicioPronto} con servicio pronto', icono: Icons.schedule_rounded),
              ]),
            ),
            const SizedBox(height: AgroEspacio.m),
            for (final a in p.activos) ...[
              FilaActivo(a, alTocar: () => _abrirActivo(a.id)),
              const SizedBox(height: AgroEspacio.s),
            ],
          ],
        );
      },
    );
  }

  Widget _listaAlquileres() {
    return FutureBuilder<PanelAlquileres>(
      future: _panelAlquileres,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return _error('No se pudieron cargar los alquileres', snap.error);
        final p = snap.data!;
        if (p.alquileres.isEmpty) {
          return ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
            PanelEstado(
              icono: Icons.handshake_outlined,
              titulo: 'Sin alquileres',
              texto: 'Registra lo que alquilas a otros (maquinaria, potreros, pastaje) y lo que tomas en alquiler: '
                  'el sistema calcula lo que va corriendo y lo que falta cobrar o pagar.',
              accion: FilledButton.tonal(onPressed: _nuevoAlquiler, child: const Text('Registrar un alquiler')),
            ),
          ]);
        }
        final t = Theme.of(context).textTheme;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 112),
          children: [
            PanelVidrio(
              padding: const EdgeInsets.all(AgroEspacio.l - 4),
              child: Row(children: [
                Expanded(child: _Saldo('Por cobrar', p.porCobrarUsd, t)),
                Expanded(child: _Saldo('Por pagar', p.porPagarUsd, t)),
              ]),
            ),
            const SizedBox(height: AgroEspacio.m),
            for (final a in p.alquileres) ...[
              FilaAlquiler(a, alTocar: () => _abrirAlquiler(a.id)),
              const SizedBox(height: AgroEspacio.s),
            ],
          ],
        );
      },
    );
  }
}

class _Saldo extends StatelessWidget {
  const _Saldo(this.etiqueta, this.monto, this.t);

  final String etiqueta;
  final double monto;
  final TextTheme t;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(etiqueta, style: t.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      Text('USD ${formatearMonto(monto)}', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
    ]);
  }
}

class FilaActivo extends StatelessWidget {
  const FilaActivo(this.a, {super.key, required this.alTocar});

  final Activo a;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final linea = [
      if (a.detalle.isNotEmpty) a.detalle else a.tipo.etiqueta,
      if (a.lecturaActual != null) lecturaTexto(a.lecturaActual!, a.medidor),
      if (a.alquiladoA != null) 'alquilado a ${a.alquiladoA}',
    ].join(' · ');
    final Widget? marca = switch (a) {
      _ when !a.activo => Etiqueta('Baja', color: esquema.onSurfaceVariant),
      _ when a.estado == EstadoActivo.enReparacion =>
        Etiqueta('En reparación', icono: Icons.report_problem_outlined, color: esquema.error),
      _ when a.servicio == EstadoServicio.vencido => Etiqueta('Servicio vencido', color: esquema.error),
      _ when a.servicio == EstadoServicio.pronto => const Etiqueta('Servicio pronto'),
      _ => null,
    };
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(children: [
          Icon(a.tipo.icono, color: a.activo ? esquema.primary : esquema.onSurfaceVariant),
          const SizedBox(width: AgroEspacio.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.nombre, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              Text(linea, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (marca != null) ...[const SizedBox(width: AgroEspacio.s), marca],
        ]),
      ),
    );
  }
}

class FilaAlquiler extends StatelessWidget {
  const FilaAlquiler(this.a, {super.key, required this.alTocar});

  final Alquiler a;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final apagado = a.estado == EstadoAlquiler.anulado;
    return FilaTranslucida(
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
        child: Row(children: [
          Icon(a.objeto.icono, color: apagado ? esquema.onSurfaceVariant : esquema.primary),
          const SizedBox(width: AgroEspacio.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                a.descripcion,
                style: t.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  decoration: apagado ? TextDecoration.lineThrough : null,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${a.sentido == Sentido.dado ? 'A' : 'De'} ${a.contraparte} · ${a.tarifaTexto}',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          const SizedBox(width: AgroEspacio.s),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(a.estado.etiqueta, style: t.labelSmall?.copyWith(color: esquema.onSurfaceVariant)),
            if (!apagado && a.saldoUsd > 0)
              Text('${a.sentido.saldo} ${formatearMonto(a.saldoUsd)}', style: t.labelMedium),
          ]),
        ]),
      ),
    );
  }
}

/// Alta o edición de un activo. En el alta devuelve el panel; en la edición, la ficha.
class ActivoSheet extends StatefulWidget {
  const ActivoSheet({super.key, required this.api, this.establecimientoId, this.activo});

  final ApiClient api;
  final String? establecimientoId;
  final Activo? activo;

  @override
  State<ActivoSheet> createState() => _ActivoSheetState();
}

class _ActivoSheetState extends State<ActivoSheet> {
  final _form = GlobalKey<FormState>();
  late final Activo? _a = widget.activo;
  late final _nombre = TextEditingController(text: _a?.nombre);
  late final _marca = TextEditingController(text: _a?.marca);
  late final _modelo = TextEditingController(text: _a?.modelo);
  late final _serial = TextEditingController(text: _a?.serial);
  late final _anio = TextEditingController(text: _a?.anio?.toString());
  late final _valor = TextEditingController(text: _a?.valorUsd == null ? '' : formatearNumero(_a!.valorUsd!, decimales: 2));
  late final _lectura = TextEditingController(text: _a == null ? '' : formatearNumero(_a.lecturaInicial));
  late final _cada = TextEditingController(text: _a?.servicioCada == null ? '' : formatearNumero(_a!.servicioCada!));
  late final _cadaDias = TextEditingController(text: _a?.servicioCadaDias?.toString());
  late final _vida = TextEditingController(text: _a?.vidaUtilAnios?.toString());
  late final _residual =
      TextEditingController(text: _a?.valorResidualUsd == null ? '' : formatearNumero(_a!.valorResidualUsd!, decimales: 2));
  late DateTime? _adquisicion = _a?.fechaAdquisicion;
  final String _id = uuidV4();

  late TipoActivo _tipo = _a?.tipo ?? TipoActivo.tractor;
  late Medidor _medidor = _a?.medidor ?? Medidor.horas;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_nombre, _marca, _modelo, _serial, _anio, _valor, _lectura, _cada, _cadaDias, _vida, _residual]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _texto(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Map<String, dynamic> _cuerpo({bool? activo}) => {
        if (_a == null) 'id': _id,
        'nombre': _nombre.text.trim(),
        'tipo': _tipo.codigo,
        'marca': ?_texto(_marca),
        'modelo': ?_texto(_modelo),
        'serial': ?_texto(_serial),
        'anio': ?leerNumero(_anio.text)?.round(),
        'valorUsd': ?leerNumero(_valor.text),
        if (_adquisicion != null) 'fechaAdquisicion': fechaIso(_adquisicion!),
        'vidaUtilAnios': ?leerNumero(_vida.text)?.round(),
        'valorResidualUsd': ?leerNumero(_residual.text),
        'medidor': _medidor.codigo,
        if (_medidor != Medidor.ninguno) ...{
          'lecturaInicial': ?leerNumero(_lectura.text),
          'servicioCada': ?leerNumero(_cada.text),
        },
        'servicioCadaDias': ?leerNumero(_cadaDias.text)?.round(),
        'activo': ?activo,
        'observacion': ?_a?.observacion,
      };

  Future<void> _guardar({bool? activo}) async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      if (_a == null) {
        final r = await widget.api.post('/api/establecimientos/${widget.establecimientoId}/activos', _cuerpo());
        if (mounted) Navigator.of(context).pop(PanelActivos.desdeJson(r as Map<String, dynamic>));
      } else {
        final r = await widget.api.put('/api/activos/${_a.id}', _cuerpo(activo: activo));
        if (mounted) Navigator.of(context).pop(ActivoDetalle.desdeJson(r as Map<String, dynamic>));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  String? _decimal(String? v, {double max = 9999999}) {
    if (v == null || v.trim().isEmpty) return null;
    final n = leerNumero(v);
    return (n == null || n < 0 || n > max) ? 'No válido' : null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const sep = SizedBox(height: AgroEspacio.m);
    final unidad = _medidor.unidad;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_a == null ? 'Nuevo activo' : 'Editar ${_a.nombre}', style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.l),
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                for (final tipo in TipoActivo.values)
                  ChoiceChip(
                    avatar: Icon(tipo.icono, size: 18),
                    label: Text(tipo.etiqueta),
                    selected: _tipo == tipo,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _tipo = tipo),
                  ),
              ]),
              sep,
              TextFormField(
                controller: _nombre,
                decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Ej. Tractor 2, Toyota blanca'),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) => (v?.trim().isEmpty ?? true) ? 'Requerido' : null,
              ),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: TextFormField(controller: _marca, decoration: const InputDecoration(labelText: 'Marca'))),
                const SizedBox(width: AgroEspacio.m),
                Expanded(child: TextFormField(controller: _modelo, decoration: const InputDecoration(labelText: 'Modelo'))),
              ]),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(controller: _serial, decoration: const InputDecoration(labelText: 'Serial o placa')),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _anio,
                    decoration: const InputDecoration(labelText: 'Año'),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return (n == null || n < 1900 || n > 2100) ? 'Año no válido' : null;
                    },
                  ),
                ),
              ]),
              sep,
              TextFormField(
                controller: _valor,
                decoration: const InputDecoration(labelText: 'Valor (opcional)', prefixText: 'USD '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _decimal(v, max: 100000000),
              ),
              CampoFecha(
                etiqueta: 'Fecha de adquisición',
                valor: _adquisicion,
                opcional: true,
                primera: DateTime(1950),
                alCambiar: (d) => setState(() => _adquisicion = d),
              ),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _vida,
                    decoration: const InputDecoration(labelText: 'Vida útil (opcional)', suffixText: 'años'),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = leerNumero(v);
                      return (n == null || n < 1 || n > 100) ? '1 a 100' : null;
                    },
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _residual,
                    decoration: const InputDecoration(labelText: 'Valor al final (opcional)', prefixText: 'USD '),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: (v) {
                      final e = _decimal(v, max: 100000000);
                      if (e != null) return e;
                      final r = leerNumero(v ?? '');
                      final valor = leerNumero(_valor.text);
                      return r != null && valor != null && r > valor ? 'Mayor que el valor' : null;
                    },
                  ),
                ),
              ]),
              const SizedBox(height: AgroEspacio.xs),
              Text('Con valor y vida útil se calcula la depreciación (lineal, desde la adquisición).',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              sep,
              SegmentedButton<Medidor>(
                segments: [for (final m in Medidor.values) ButtonSegment(value: m, label: Text(m.etiqueta))],
                selected: {_medidor},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _medidor = s.first),
              ),
              if (_medidor != Medidor.ninguno) ...[
                sep,
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      controller: _lectura,
                      decoration: InputDecoration(labelText: 'Lectura actual', suffixText: unidad),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: _decimal,
                    ),
                  ),
                  const SizedBox(width: AgroEspacio.m),
                  Expanded(
                    child: TextFormField(
                      controller: _cada,
                      decoration: InputDecoration(labelText: 'Servicio cada', suffixText: unidad),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: _decimal,
                    ),
                  ),
                ]),
              ],
              sep,
              TextFormField(
                controller: _cadaDias,
                decoration: const InputDecoration(
                  labelText: 'Servicio cada (días)',
                  helperText: 'Lo que llegue primero: horas, km o días',
                  suffixText: 'días',
                ),
                keyboardType: TextInputType.number,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  final n = leerNumero(v);
                  return (n == null || n < 1 || n > 3650) ? 'Entre 1 y 3.650' : null;
                },
              ),
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: _a == null ? 'Registrar' : 'Guardar', cargando: _enviando, alPresionar: _guardar),
              if (_a != null) ...[
                const SizedBox(height: AgroEspacio.s),
                TextButton(
                  onPressed: _enviando ? null : () => _guardar(activo: !_a.activo),
                  child: Text(_a.activo ? 'Dar de baja' : 'Reactivar'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
