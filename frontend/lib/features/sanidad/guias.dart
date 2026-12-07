/// Guías de movilización (SIGMAV, INSAI): modelos, listado, ficha, alta y el
/// selector que usa la venta. La guía se tramita en SIGMAV; aquí se registra
/// con su número y lo que ampara, y la venta se enlaza con ella.
library;

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../finanzas/factura.dart';
import '../lotes/modelos.dart';
import '../offline/barra_sincronizacion.dart';
import '../produccion/modelos.dart';
import '../produccion/traslado_page.dart';
import '../produccion/venta_varios_page.dart';

// ---------------------------------------------------------------------------
// Modelos (espejo de GuiasDtos)
// ---------------------------------------------------------------------------

enum MotivoGuia {
  venta('VENTA', 'Venta'),
  beneficio('BENEFICIO', 'Beneficio (matadero)'),
  feria('FERIA', 'Feria o subasta'),
  traslado('TRASLADO', 'Traslado entre fincas'),
  otro('OTRO', 'Otro');

  const MotivoGuia(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static MotivoGuia desde(String c) => MotivoGuia.values.firstWhere((m) => m.codigo == c);
}

enum EstadoGuia {
  vigente('VIGENTE', 'Vigente'),
  vencida('VENCIDA', 'Vencida'),
  usada('USADA', 'Usada'),
  anulada('ANULADA', 'Anulada');

  const EstadoGuia(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoGuia desde(String c) => EstadoGuia.values.firstWhere((e) => e.codigo == c);

  Color color(ColorScheme e) => switch (this) {
        EstadoGuia.vigente => e.primary,
        EstadoGuia.vencida => e.error,
        _ => e.onSurfaceVariant,
      };
}

enum TipoCertificado {
  brucelosis('BRUCELOSIS', 'Brucelosis'),
  tuberculosis('TUBERCULOSIS', 'Tuberculosis'),
  otro('OTRO', 'Otro');

  const TipoCertificado(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static TipoCertificado desde(String c) => TipoCertificado.values.firstWhere((t) => t.codigo == c);
}

class CertificadoGuia {
  const CertificadoGuia(this.tipo, this.numero, this.fecha);
  CertificadoGuia.desdeJson(Map<String, dynamic> j)
      : tipo = TipoCertificado.desde(j['tipo'] as String),
        numero = j['numero'] as String?,
        fecha = j['fecha'] == null ? null : DateTime.parse(j['fecha'] as String);

  final TipoCertificado tipo;
  final String? numero;
  final DateTime? fecha;
}

class AnimalGuia {
  AnimalGuia.desdeJson(Map<String, dynamic> j)
      : animal = AnimalRef.desdeJson(j['animal'] as Map<String, dynamic>),
        vendido = j['vendido'] as bool;
  final AnimalRef animal;
  final bool vendido;
}

class LoteGuia {
  LoteGuia.desdeJson(Map<String, dynamic> j)
      : loteId = j['loteId'] as String,
        codigo = j['codigo'] as String?,
        cantidad = (j['cantidad'] as num).toInt(),
        vendidos = (j['vendidos'] as num).toInt();
  final String loteId;
  final String? codigo;
  final int cantidad;
  final int vendidos;
}

/// Una guía: el listado trae lo básico; la ficha, además, lo que ampara.
class Guia {
  const Guia({
    required this.id,
    required this.numero,
    required this.motivo,
    required this.emitida,
    required this.vence,
    required this.destino,
    required this.estado,
    required this.cabezas,
    this.vendidos = 0,
    this.documentoId,
    this.documentoTipo,
    this.destinoRif,
    this.destinoUbicacion,
    this.transportista,
    this.placa,
    this.certificados = const [],
    this.observacion,
    this.motivoAnulacion,
    this.animales = const [],
    this.lotes = const [],
    this.establecimientoId = '',
  });

  factory Guia.desdeJson(Map<String, dynamic> j) => Guia(
        id: j['id'] as String,
        numero: j['numero'] as String,
        motivo: MotivoGuia.desde(j['motivo'] as String),
        emitida: DateTime.parse(j['emitida'] as String),
        vence: DateTime.parse(j['vence'] as String),
        destino: j['destino'] as String,
        estado: EstadoGuia.desde(j['estado'] as String),
        cabezas: (j['cabezas'] as num).toInt(),
        vendidos: (j['vendidos'] as num? ?? 0).toInt(),
        documentoId: j['documentoId'] as String?,
        documentoTipo: j['documentoTipo'] as String?,
        destinoRif: j['destinoRif'] as String?,
        destinoUbicacion: j['destinoUbicacion'] as String?,
        transportista: j['transportista'] as String?,
        placa: j['placa'] as String?,
        certificados: [
          for (final c in j['certificados'] as List<dynamic>? ?? const [])
            CertificadoGuia.desdeJson(c as Map<String, dynamic>),
        ],
        observacion: j['observacion'] as String?,
        motivoAnulacion: j['motivoAnulacion'] as String?,
        animales: [
          for (final a in j['animales'] as List<dynamic>? ?? const []) AnimalGuia.desdeJson(a as Map<String, dynamic>),
        ],
        lotes: [for (final l in j['lotes'] as List<dynamic>? ?? const []) LoteGuia.desdeJson(l as Map<String, dynamic>)],
        establecimientoId: j['establecimientoId'] as String? ?? '',
      );

  final String id;
  final String establecimientoId;
  final String numero;
  final MotivoGuia motivo;
  final DateTime emitida;
  final DateTime vence;
  final String destino;
  final EstadoGuia estado;
  final int cabezas;
  final int vendidos;
  final String? documentoId;
  final String? documentoTipo;
  final String? destinoRif;
  final String? destinoUbicacion;
  final String? transportista;
  final String? placa;
  final List<CertificadoGuia> certificados;
  final String? observacion;
  final String? motivoAnulacion;
  final List<AnimalGuia> animales;
  final List<LoteGuia> lotes;

  bool get documentoEsPdf => documentoTipo == 'application/pdf';
  String get resumen => '${motivo.etiqueta} · $destino · vence ${formatearFecha(vence)}';
}

// ---------------------------------------------------------------------------
// Selector para la venta
// ---------------------------------------------------------------------------

/// Elige la guía vigente que ampara a un animal (o a un lote) para la venta,
/// o registra una nueva con ese animal ya marcado. Null si se canceló.
Future<Guia?> elegirGuiaVenta(
  BuildContext context, {
  required ApiClient api,
  required String establecimientoId,
  AnimalRef? animal,
  Lote? lote,
}) {
  return showModalBottomSheet<Guia>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (_) => _SelectorGuia(api: api, establecimientoId: establecimientoId, animal: animal, lote: lote),
  );
}

class _SelectorGuia extends StatefulWidget {
  const _SelectorGuia({required this.api, required this.establecimientoId, this.animal, this.lote});

  final ApiClient api;
  final String establecimientoId;
  final AnimalRef? animal;
  final Lote? lote;

  @override
  State<_SelectorGuia> createState() => _SelectorGuiaState();
}

class _SelectorGuiaState extends State<_SelectorGuia> {
  List<Guia>? _guias;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final filtro = widget.animal != null ? 'animalId=${widget.animal!.id}' : 'loteId=${widget.lote!.id}';
    try {
      final r = await widget.api.leer('/api/establecimientos/${widget.establecimientoId}/guias?$filtro') as List<dynamic>;
      if (!mounted) return;
      setState(() => _guias = [
            for (final g in r)
              if (Guia.desdeJson(g as Map<String, dynamic>) case final x
                  when x.estado == EstadoGuia.vigente && x.motivo != MotivoGuia.traslado)
                x,
          ]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _nueva() async {
    final g = await mostrarNuevaGuia(context,
        api: widget.api, establecimientoId: widget.establecimientoId, animal: widget.animal, lote: widget.lote);
    if (g != null && mounted) Navigator.of(context).pop(g);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final guias = _guias;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Guía de movilización', style: t.headlineSmall),
          Text(
            widget.animal != null
                ? 'Guías vigentes que amparan a ${widget.animal!.titulo}'
                : 'Guías vigentes que amparan al lote ${widget.lote!.codigo}',
            style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
          ),
          const SizedBox(height: AgroEspacio.m),
          if (_error != null)
            MensajeError(_error!)
          else if (guias == null)
            const LinearProgressIndicator()
          else if (guias.isEmpty)
            Text('No hay una guía vigente para este movimiento. Regístrala con el número que te dio SIGMAV.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant))
          else
            for (final g in guias)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.local_shipping_outlined, color: esquema.primary),
                title: Text(g.numero),
                subtitle: Text(g.resumen),
                onTap: () => Navigator.of(context).pop(g),
              ),
          const SizedBox(height: AgroEspacio.m),
          OutlinedButton.icon(
            onPressed: _nueva,
            icon: const Icon(Icons.add),
            label: const Text('Registrar guía nueva'),
          ),
        ],
      ),
    );
  }
}

/// Fila de la venta: muestra la guía elegida o el botón para elegirla.
class CampoGuiaVenta extends StatelessWidget {
  const CampoGuiaVenta({super.key, required this.guia, required this.alElegir, required this.alQuitar});

  final Guia? guia;
  final VoidCallback alElegir;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final g = guia;
    if (g == null) {
      return OutlinedButton.icon(
        onPressed: alElegir,
        icon: const Icon(Icons.local_shipping_outlined),
        label: const Text('Elegir o registrar la guía SIGMAV'),
      );
    }
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Guía de movilización SIGMAV',
        suffixIcon: IconButton(tooltip: 'Quitar la guía', icon: const Icon(Icons.close_rounded), onPressed: alQuitar),
      ),
      child: InkWell(
        onTap: alElegir,
        child: Text('${g.numero} · vence ${formatearFecha(g.vence)}'),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Alta
// ---------------------------------------------------------------------------

/// Registra una guía ya tramitada en SIGMAV. Sin señal queda en la cola y
/// devuelve igual la guía (con su id), para enlazarla a la venta.
Future<Guia?> mostrarNuevaGuia(
  BuildContext context, {
  required ApiClient api,
  required String establecimientoId,
  AnimalRef? animal,
  Lote? lote,
}) {
  return showModalBottomSheet<Guia>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _NuevaGuia(api: api, establecimientoId: establecimientoId, animal: animal, lote: lote),
  );
}

class _NuevaGuia extends StatefulWidget {
  const _NuevaGuia({required this.api, required this.establecimientoId, this.animal, this.lote});

  final ApiClient api;
  final String establecimientoId;
  final AnimalRef? animal;
  final Lote? lote;

  @override
  State<_NuevaGuia> createState() => _NuevaGuiaState();
}

class _NuevaGuiaState extends State<_NuevaGuia> {
  final _form = GlobalKey<FormState>();
  final _numero = TextEditingController();
  final _destino = TextEditingController();
  final _rif = TextEditingController();
  final _ubicacion = TextEditingController();
  final _transportista = TextEditingController();
  final _placa = TextEditingController();
  final _brucelosis = TextEditingController();
  final _tuberculosis = TextEditingController();
  final String _id = uuidV4();

  MotivoGuia _motivo = MotivoGuia.venta;
  DateTime _emitida = DateTime.now();
  late DateTime _vence = DateTime.now().add(const Duration(days: 3));
  bool _conBrucelosis = false;
  bool _conTuberculosis = false;

  List<Animal>? _animales;
  List<Lote>? _lotes;
  late final Set<String> _elegidos = {?widget.animal?.id};
  late final Map<String, TextEditingController> _cantidades = {};
  bool _enviando = false;
  String? _error;

  static final _patronRif = RegExp(r'^[VEJPGvejpg]-?\d{8}-?\d$');

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in [_numero, _destino, _rif, _ubicacion, _transportista, _placa, _brucelosis, _tuberculosis,
      ..._cantidades.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    final base = '/api/establecimientos/${widget.establecimientoId}';
    try {
      final r = await Future.wait([widget.api.leer('$base/animales'), widget.api.leer('$base/lotes')]);
      if (!mounted) return;
      setState(() {
        _animales = [for (final a in r[0] as List<dynamic>) Animal.desdeJson(a as Map<String, dynamic>)];
        _lotes = [for (final l in r[1] as List<dynamic>) Lote.desdeJson(l as Map<String, dynamic>)];
        for (final l in _lotes!) {
          _cantidades[l.id] = TextEditingController(
              text: l.id == widget.lote?.id ? l.cantidadActual.toString() : '');
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  String? _limpio(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _elegirAnimales() async {
    final r = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _DialogoAnimales(animales: _animales ?? const [], elegidos: _elegidos),
    );
    if (r != null) {
      setState(() => _elegidos
        ..clear()
        ..addAll(r));
    }
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final lotes = [
      for (final l in _lotes ?? const <Lote>[])
        if (int.tryParse(_cantidades[l.id]!.text.trim()) case final n? when n > 0) {'loteId': l.id, 'cantidad': n},
    ];
    if (_elegidos.isEmpty && lotes.isEmpty) {
      setState(() => _error = 'Marca los animales o lotes que ampara la guía');
      return;
    }
    if (_vence.isBefore(DateTime(_emitida.year, _emitida.month, _emitida.day))) {
      setState(() => _error = 'La guía no puede vencer antes de emitirse');
      return;
    }
    final cuerpo = <String, dynamic>{
      'id': _id,
      'numero': _numero.text.trim().toUpperCase(),
      'motivo': _motivo.codigo,
      'emitida': fechaIso(_emitida),
      'vence': fechaIso(_vence),
      'destino': _destino.text.trim(),
      'destinoRif': ?_limpio(_rif),
      'destinoUbicacion': ?_limpio(_ubicacion),
      'transportista': ?_limpio(_transportista),
      'placa': ?_limpio(_placa)?.toUpperCase(),
      'certificados': [
        if (_conBrucelosis) {'tipo': 'BRUCELOSIS', 'numero': ?_limpio(_brucelosis)},
        if (_conTuberculosis) {'tipo': 'TUBERCULOSIS', 'numero': ?_limpio(_tuberculosis)},
      ],
      if (_elegidos.isNotEmpty) 'animalIds': _elegidos.toList(),
      if (lotes.isNotEmpty) 'lotes': lotes,
    };
    setState(() => _enviando = true);
    try {
      final r = await widget.api.enviarConCola('/api/establecimientos/${widget.establecimientoId}/guias', cuerpo,
          descripcion: 'Guía ${cuerpo['numero']}', animalId: widget.animal?.id ?? widget.lote?.id);
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          Navigator.of(context).pop(Guia.desdeJson(respuesta as Map<String, dynamic>));
        case EnCola():
          avisarEnCola(context);
          // Se devuelve igual: la venta que la use va detrás en la misma cola.
          Navigator.of(context).pop(Guia(
            id: _id,
            numero: cuerpo['numero'] as String,
            motivo: _motivo,
            emitida: _emitida,
            vence: _vence,
            destino: cuerpo['destino'] as String,
            estado: EstadoGuia.vigente,
            cabezas: _elegidos.length + lotes.fold<int>(0, (s, l) => s + (l['cantidad'] as int)),
          ));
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
    final hoy = DateTime.now();
    final lotes = (_lotes ?? const <Lote>[]).where((l) => l.activo).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Registrar guía SIGMAV', style: t.headlineSmall),
              Text('Con los datos de la guía que emitió el INSAI',
                  style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
              const SizedBox(height: AgroEspacio.l),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _numero,
                    decoration: const InputDecoration(labelText: 'N° de guía'),
                    textCapitalization: TextCapitalization.characters,
                    validator: (v) => (v?.trim().isEmpty ?? true) ? 'Indica el número' : null,
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: DropdownButtonFormField<MotivoGuia>(
                    initialValue: _motivo,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Motivo'),
                    items: [
                      for (final m in MotivoGuia.values) DropdownMenuItem(value: m, child: Text(m.etiqueta)),
                    ],
                    onChanged: (m) => setState(() => _motivo = m ?? _motivo),
                  ),
                ),
              ]),
              sep,
              Row(children: [
                Expanded(
                  child: CampoFecha(
                    etiqueta: 'Emitida',
                    valor: _emitida,
                    alCambiar: (d) => setState(() {
                      _emitida = d ?? _emitida;
                      if (_vence.isBefore(_emitida)) _vence = _emitida;
                    }),
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: CampoFecha(
                    etiqueta: 'Vence',
                    valor: _vence,
                    primera: _emitida,
                    ultima: hoy.add(const Duration(days: 90)),
                    alCambiar: (d) => setState(() => _vence = d ?? _vence),
                  ),
                ),
              ]),
              sep,
              TextFormField(
                controller: _destino,
                decoration: const InputDecoration(labelText: 'Destino', hintText: 'Finca, matadero, feria o comprador'),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v?.trim().isEmpty ?? true) ? 'Indica el destino' : null,
              ),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _rif,
                    decoration: const InputDecoration(labelText: 'RIF del destino (opcional)', hintText: 'J-12345678-9'),
                    validator: (v) =>
                        v == null || v.trim().isEmpty || _patronRif.hasMatch(v.trim()) ? null : 'RIF no válido',
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _ubicacion,
                    decoration: const InputDecoration(labelText: 'Municipio y estado (opcional)'),
                    textCapitalization: TextCapitalization.words,
                  ),
                ),
              ]),
              sep,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: TextFormField(
                    controller: _transportista,
                    decoration: const InputDecoration(labelText: 'Transportista (opcional)'),
                    textCapitalization: TextCapitalization.words,
                  ),
                ),
                const SizedBox(width: AgroEspacio.m),
                Expanded(
                  child: TextFormField(
                    controller: _placa,
                    decoration: const InputDecoration(labelText: 'Placa (opcional)'),
                    textCapitalization: TextCapitalization.characters,
                  ),
                ),
              ]),
              sep,
              Text('Certificados', style: t.titleSmall),
              _certificado('Brucelosis', _conBrucelosis, (v) => setState(() => _conBrucelosis = v), _brucelosis),
              _certificado(
                  'Tuberculosis', _conTuberculosis, (v) => setState(() => _conTuberculosis = v), _tuberculosis),
              sep,
              Text('Qué ampara', style: t.titleSmall),
              const SizedBox(height: AgroEspacio.s),
              if (_animales == null && _error == null)
                const LinearProgressIndicator()
              else ...[
                if ((_animales ?? const []).isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _elegirAnimales,
                    icon: const Icon(Icons.checklist_rounded),
                    label: Text(_elegidos.isEmpty
                        ? 'Elegir animales'
                        : '${_elegidos.length} ${_elegidos.length == 1 ? 'animal' : 'animales'} · cambiar'),
                  ),
                for (final l in lotes) ...[
                  const SizedBox(height: AgroEspacio.s),
                  TextFormField(
                    controller: _cantidades[l.id],
                    decoration: InputDecoration(
                      labelText: 'Lote ${l.codigo} (opcional)',
                      helperText: 'Hay ${formatearEntero(l.cantidadActual)} ${l.animales}',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = int.tryParse(v.trim());
                      return n == null || n < 0 || n > l.cantidadActual ? 'Entre 0 y ${l.cantidadActual}' : null;
                    },
                  ),
                ],
              ],
              if (_error != null) ...[sep, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(texto: 'Guardar guía', cargando: _enviando, alPresionar: _guardar),
            ],
          ),
        ),
      ),
    );
  }

  Widget _certificado(String nombre, bool activo, ValueChanged<bool> alCambiar, TextEditingController numero) {
    return Column(children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(nombre),
        value: activo,
        onChanged: alCambiar,
      ),
      if (activo)
        TextFormField(
          controller: numero,
          decoration: InputDecoration(labelText: 'N° de certificado de $nombre (opcional)'),
        ),
    ]);
  }
}

class _DialogoAnimales extends StatefulWidget {
  const _DialogoAnimales({required this.animales, required this.elegidos});

  final List<Animal> animales;
  final Set<String> elegidos;

  @override
  State<_DialogoAnimales> createState() => _DialogoAnimalesState();
}

class _DialogoAnimalesState extends State<_DialogoAnimales> {
  late final Set<String> _elegidos = {...widget.elegidos};
  String _filtro = '';

  @override
  Widget build(BuildContext context) {
    final f = _filtro.toLowerCase();
    final lista = widget.animales
        .where((a) => f.isEmpty || a.titulo.toLowerCase().contains(f) || (a.rodeo?.nombre.toLowerCase().contains(f) ?? false))
        .toList();
    return AlertDialog(
      title: Text('Animales (${_elegidos.length})'),
      content: SizedBox(
        width: 420,
        height: 480,
        child: Column(children: [
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Buscar por arete o rodeo'),
            onChanged: (v) => setState(() => _filtro = v.trim()),
          ),
          const SizedBox(height: AgroEspacio.s),
          Expanded(
            child: ListView(children: [
              for (final a in lista)
                CheckboxListTile(
                  value: _elegidos.contains(a.id),
                  title: Text(a.titulo),
                  subtitle: a.rodeo == null ? null : Text(a.rodeo!.nombre),
                  onChanged: (v) => setState(() => v == true ? _elegidos.add(a.id) : _elegidos.remove(a.id)),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _elegidos), child: const Text('Listo')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Listado y ficha
// ---------------------------------------------------------------------------

class GuiasPage extends StatefulWidget {
  const GuiasPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<GuiasPage> createState() => _GuiasPageState();
}

class _GuiasPageState extends State<GuiasPage> {
  List<Guia>? _guias;
  bool _conAnuladas = false;
  String? _error;

  ApiClient get _api => widget.sesion.api;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = await _api.leer('/api/establecimientos/${widget.establecimiento.id}/guias'
          '${_conAnuladas ? '?incluirAnuladas=true' : ''}') as List<dynamic>;
      if (mounted) {
        setState(() {
          _guias = [for (final g in r) Guia.desdeJson(g as Map<String, dynamic>)];
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _nueva() async {
    final g = await mostrarNuevaGuia(context, api: _api, establecimientoId: widget.establecimiento.id);
    if (g != null && mounted) _cargar();
  }

  Future<void> _abrir(Guia g) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => GuiaPage(sesion: widget.sesion, guiaId: g.id, titulo: g.numero),
    ));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final guias = _guias;
    return PantallaHierbas(
      titulo: 'Guías de movilización',
      subtitulo: widget.establecimiento.nombre,
      acciones: [
        IconButton(
          tooltip: _conAnuladas ? 'Ocultar anuladas' : 'Ver anuladas',
          icon: Icon(_conAnuladas ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: () {
            setState(() => _conAnuladas = !_conAnuladas);
            _cargar();
          },
        ),
      ],
      botonFlotante: widget.sesion.perfil!.rol.puedeEscribir
          ? FloatingActionButton.extended(
              onPressed: _nueva,
              icon: const Icon(Icons.add),
              label: const Text('Registrar guía'),
            )
          : null,
      cuerpo: _error != null && guias == null
          ? Padding(
              padding: const EdgeInsets.all(AgroEspacio.l),
              child: PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudieron cargar las guías',
                texto: _error!,
                accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
              ),
            )
          : guias == null
              ? const Center(child: CircularProgressIndicator())
              : guias.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(AgroEspacio.l),
                      child: PanelEstado(
                        icono: Icons.local_shipping_outlined,
                        titulo: 'Sin guías registradas',
                        texto: 'Tramita la guía en SIGMAV y regístrala aquí con su número: '
                            'así cada venta queda enlazada a la guía que la ampara.',
                        accion: widget.sesion.perfil!.rol.puedeEscribir
                            ? FilledButton(
                                onPressed: _nueva,
                                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                                child: const Text('Registrar guía'),
                              )
                            : null,
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _cargar,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
                        itemCount: guias.length,
                        separatorBuilder: (_, _) => const SizedBox(height: AgroEspacio.s),
                        itemBuilder: (_, i) {
                          final g = guias[i];
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 820),
                              child: FilaTranslucida(
                                alTocar: () => _abrir(g),
                                child: ListTile(
                                  leading: Icon(Icons.local_shipping_outlined, color: g.estado.color(esquema)),
                                  title: Text(g.numero),
                                  subtitle: Text('${g.resumen}\n'
                                      '${formatearEntero(g.cabezas)} cabezas · ${formatearEntero(g.vendidos)} vendidas',
                                      style: t.bodySmall),
                                  isThreeLine: true,
                                  trailing: Etiqueta(g.estado.etiqueta, color: g.estado.color(esquema)),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

class GuiaPage extends StatefulWidget {
  const GuiaPage({super.key, required this.sesion, required this.guiaId, required this.titulo});

  final Sesion sesion;
  final String guiaId;
  final String titulo;

  @override
  State<GuiaPage> createState() => _GuiaPageState();
}

class _GuiaPageState extends State<GuiaPage> {
  Guia? _guia;
  String? _error;
  bool _subiendo = false;

  ApiClient get _api => widget.sesion.api;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final j = await _api.leer('/api/guias/${widget.guiaId}');
      if (mounted) {
        setState(() {
          _guia = Guia.desdeJson(j as Map<String, dynamic>);
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _adjuntar() async {
    final f = await elegirFactura(context,
        consejoFoto: 'La guía impresa completa, con buena luz', consejoPdf: 'El PDF que descargaste de SIGMAV');
    if (f == null || !mounted) return;
    setState(() => _subiendo = true);
    try {
      final j = await _api.subir('/api/guias/${widget.guiaId}/documento', 'archivo', f.bytes, f.nombre);
      if (mounted) setState(() => _guia = Guia.desdeJson(j as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  void _verDocumento(Guia g) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VisorDocumentoPage(
        api: _api,
        archivoId: g.documentoId!,
        esPdf: g.documentoEsPdf,
        titulo: 'Guía ${g.numero}',
        nombrePdf: 'guia-${g.numero}.pdf',
      ),
    ));
  }

  Future<void> _anular() async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Anular la guía?'),
        content: TextField(
          controller: motivo,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Motivo'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular')),
        ],
      ),
    );
    final texto = motivo.text.trim();
    motivo.dispose();
    if (ok != true || texto.isEmpty || !mounted) return;
    try {
      final j = await _api.post('/api/guias/${widget.guiaId}/anular', {'motivo': texto});
      if (mounted) setState(() => _guia = Guia.desdeJson(j as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _guia;
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    return PantallaHierbas(
      titulo: 'Guía ${g?.numero ?? widget.titulo}',
      subtitulo: g?.estado.etiqueta,
      acciones: [
        if (g != null && puedeEscribir && g.estado != EstadoGuia.anulada)
          IconButton(tooltip: 'Anular la guía', icon: const Icon(Icons.block_outlined), onPressed: _anular),
      ],
      cuerpo: _error != null && g == null
          ? Padding(
              padding: const EdgeInsets.all(AgroEspacio.l),
              child: PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudo cargar la guía',
                texto: _error!,
                accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
              ),
            )
          : g == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 820),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            _datos(g, puedeEscribir),
                            const SizedBox(height: AgroEspacio.m),
                            _amparo(g, puedeEscribir),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _datos(Guia g, bool puedeEscribir) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    Widget fila(String k, String? v) => v == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(k, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant))),
              Expanded(child: Text(v, style: t.bodyMedium)),
            ]),
          );
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(g.numero, style: t.titleLarge)),
          Etiqueta(g.estado.etiqueta, color: g.estado.color(esquema)),
        ]),
        const SizedBox(height: AgroEspacio.s),
        fila('Motivo', g.motivo.etiqueta),
        fila('Emitida', formatearFecha(g.emitida)),
        fila('Vence', formatearFecha(g.vence)),
        fila('Destino', g.destino),
        fila('RIF', g.destinoRif),
        fila('Ubicación', g.destinoUbicacion),
        fila('Transporte', [?g.transportista, ?g.placa].join(' · ').ifEmpty),
        for (final c in g.certificados)
          fila(c.tipo.etiqueta, [c.numero ?? 'Sin número', if (c.fecha != null) formatearFecha(c.fecha!)].join(' · ')),
        fila('Anulada', g.motivoAnulacion),
        const SizedBox(height: AgroEspacio.m),
        Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
          if (g.documentoId != null)
            OutlinedButton.icon(
              onPressed: () => _verDocumento(g),
              icon: Icon(g.documentoEsPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
              label: const Text('Ver la guía'),
            ),
          if (puedeEscribir && g.estado != EstadoGuia.anulada)
            OutlinedButton.icon(
              onPressed: _subiendo ? null : _adjuntar,
              icon: _subiendo
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.attach_file),
              label: Text(g.documentoId == null ? 'Adjuntar foto o PDF' : 'Cambiar el documento'),
            ),
        ]),
      ]),
    );
  }

  Future<void> _venderVarios(Guia g, List<AnimalRef> porVender) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => VentaVariosPage(api: _api, establecimientoId: g.establecimientoId, animales: porVender, guia: g),
    ));
    if (ok == true && mounted) _cargar();
  }

  Future<void> _trasladar(Guia g, List<AnimalRef> porMover) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TrasladoPage(api: _api, establecimientoId: g.establecimientoId, animales: porMover, guia: g),
    ));
    if (ok == true && mounted) _cargar();
  }

  Widget _amparo(Guia g, bool puedeEscribir) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final porVender = [for (final a in g.animales) if (!a.vendido) a.animal];
    final esTraslado = g.motivo == MotivoGuia.traslado;
    final vigente = puedeEscribir && g.estado == EstadoGuia.vigente;
    final puedeVender = vigente && !esTraslado;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Qué ampara', style: t.titleMedium),
        Text(
            '${formatearEntero(g.cabezas)} cabezas · ${formatearEntero(g.vendidos)} '
            '${esTraslado ? 'trasladadas' : 'vendidas'} con esta guía',
            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
        if (vigente && esTraslado && porVender.isNotEmpty) ...[
          const SizedBox(height: AgroEspacio.s),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => _trasladar(g, porVender),
            icon: const Icon(Icons.local_shipping_outlined),
            label: Text(porVender.length == 1 ? 'Trasladar el animal' : 'Trasladar los ${porVender.length} que faltan'),
          ),
        ],
        if (puedeVender && porVender.length > 1) ...[
          const SizedBox(height: AgroEspacio.s),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => _venderVarios(g, porVender),
            icon: const Icon(Icons.sell_outlined),
            label: Text('Vender los ${porVender.length} que faltan'),
          ),
        ],
        const SizedBox(height: AgroEspacio.s),
        for (final a in g.animales)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(a.vendido ? Icons.check_circle_outline : Icons.circle_outlined,
                color: a.vendido ? esquema.primary : esquema.onSurfaceVariant),
            title: Text(a.animal.titulo),
            trailing: a.vendido ? Etiqueta(esTraslado ? 'Trasladado' : 'Vendido') : null,
          ),
        for (final l in g.lotes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.egg_outlined, color: esquema.primary),
            title: Text('Lote ${l.codigo ?? ''}'),
            subtitle: Text('${formatearEntero(l.cantidad)} amparados · ${formatearEntero(l.vendidos)} vendidos'),
          ),
      ]),
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
