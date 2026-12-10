import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/graficas.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../economia/panel_economia.dart';
import '../establecimientos/establecimiento.dart';
import '../identificacion/foto_animal.dart';
import '../offline/barra_sincronizacion.dart';
import '../identificacion/qr_animal.dart';
import '../peso_foto/estimar_peso_page.dart';
import '../sanidad/aplicacion_sheet.dart';
import 'modelos.dart';
import 'nuevo_evento_sheet.dart';
import 'traslado_page.dart';

/// Ficha del animal: datos, indicadores e historial de eventos.
class AnimalPage extends StatefulWidget {
  const AnimalPage({super.key, required this.sesion, required this.animalId, required this.establecimiento});

  final Sesion sesion;
  final String animalId;
  final Establecimiento establecimiento;

  @override
  State<AnimalPage> createState() => _AnimalPageState();
}

class _AnimalPageState extends State<AnimalPage> {
  AnimalDetalle? _detalle;
  String? _error;

  ApiClient get _api => widget.sesion.api;
  Offline get _offline => widget.sesion.offline;
  int _enCola = 0;

  @override
  void initState() {
    super.initState();
    _enCola = _offline.deAnimal(widget.animalId).length;
    _offline.addListener(_alCambiarCola);
    _cargar();
  }

  @override
  void dispose() {
    _offline.removeListener(_alCambiarCola);
    super.dispose();
  }

  /// Cuando se envía algo de este animal que estaba en cola, la ficha se recalcula en el servidor.
  void _alCambiarCola() {
    final ahora = _offline.deAnimal(widget.animalId).length;
    final seEnvio = ahora < _enCola;
    setState(() => _enCola = ahora);
    if (seEnvio) _cargar();
  }

  /// Ficha armada con el alta en cola (sin señal), no con la del servidor.
  bool _local = false;

  Pendiente? get _altaEnCola => _offline.cola
      .where((p) => !p.rechazado && p.ruta.endsWith('/animales') && p.cuerpo['id'] == widget.animalId)
      .firstOrNull;

  Future<void> _cargar() async {
    try {
      final j = await _api.leer('/api/animales/${widget.animalId}') as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _detalle = AnimalDetalle.desdeJson(j);
          _local = false;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      // Dado de alta sin señal y todavía en cola: ficha local con los datos del alta.
      final alta = _altaEnCola;
      if (alta != null) {
        if (mounted) {
          setState(() {
            _detalle = AnimalDetalle.local(alta.cuerpo, establecimientoId: widget.establecimiento.id);
            _local = true;
            _error = null;
          });
        }
        return;
      }
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _registrarEvento([TipoEvento? tipoInicial]) async {
    final d = _detalle!;
    final nuevo = await mostrarNuevoEvento(context,
        api: _api, detalle: d, establecimientoId: widget.establecimiento.id, tipoInicial: tipoInicial);
    if (nuevo != null && mounted) {
      setState(() => _detalle = nuevo);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Evento registrado')));
    }
  }

  Future<void> _aplicarMedicamento() async {
    final r = await mostrarAplicacion(context,
        api: _api, establecimientoId: widget.establecimiento.id, animal: _detalle!.animal);
    if (r == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensajeAplicacion(r))));
    _cargar();
  }

  Future<void> _anular(Evento e) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Anular ${e.tipo.etiqueta.toLowerCase()}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('El evento queda en el historial marcado como anulado y deja de contar para el estado del animal.'),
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
      final r = await _api.enviarConCola('/api/animales/${widget.animalId}/eventos', {
        'id': uuidV4(),
        'tipo': 'ANULACION',
        'datos': {'eventoId': e.id, if (texto.isNotEmpty) 'motivo': texto},
      }, descripcion: 'Anulación · ${_detalle?.animal.identificacion ?? ''}', animalId: widget.animalId);
      if (!mounted) return;
      switch (r) {
        case Enviado(:final respuesta):
          setState(() => _detalle = AnimalDetalle.desdeJson(respuesta as Map<String, dynamic>));
        case EnCola():
          avisarEnCola(context);
      }
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.mensaje)));
    }
  }

  Future<void> _cambiarFoto() async {
    final nuevo = await cambiarFotoAnimal(context, api: _api, animalId: widget.animalId);
    if (nuevo != null && mounted) {
      setState(() => _detalle = nuevo);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto guardada')));
    }
  }

  Future<void> _pesoPorFoto() async {
    final nuevo = await Navigator.of(context).push(MaterialPageRoute<AnimalDetalle>(
      builder: (_) => EstimarPesoPage(api: _api, animal: _detalle!.animal),
    ));
    if (nuevo != null && mounted) {
      setState(() => _detalle = nuevo);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pesaje por foto guardado')));
    }
  }

  Future<void> _trasladar() async {
    final a = _detalle!.animal;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TrasladoPage(
        api: _api,
        establecimientoId: a.establecimientoId ?? widget.establecimiento.id,
        animales: [AnimalRef(a.id, a.identificacion, a.nombre)],
      ),
    ));
    if (ok != true || !mounted) return;
    // Ya no es de esta finca: se vuelve a la lista, que se recarga.
    final mensajero = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    mensajero.showSnackBar(SnackBar(content: Text('${a.identificacion} trasladado')));
  }

  void _abrirOtro(String id) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AnimalPage(sesion: widget.sesion, animalId: id, establecimiento: widget.establecimiento),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final d = _detalle;
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    final activo = d?.animal.estado == EstadoAnimal.activo;

    return PantallaHierbas(
      titulo: d?.animal.titulo ?? 'Animal',
      subtitulo: d == null ? null : [d.animal.categoria, d.animal.raza?.nombre].whereType<String>().join(' · '),
      acciones: [
        if (d?.qrUrl != null && !_local)
          IconButton(
            tooltip: 'QR del arete',
            icon: const Icon(Icons.qr_code_2_rounded),
            onPressed: () => mostrarQrAnimal(context, detalle: d!, finca: widget.establecimiento.nombre),
          ),
        if (d != null && activo && puedeEscribir && !_local)
          IconButton(
            tooltip: 'Trasladar a otra finca',
            icon: const Icon(Icons.local_shipping_outlined),
            onPressed: _trasladar,
          ),
      ],
      botonFlotante: d != null && activo && puedeEscribir
          ? FloatingActionButton.extended(
              onPressed: _registrarEvento,
              icon: const Icon(Icons.add),
              label: const Text('Registrar evento'),
            )
          : null,
      cuerpo: _error != null
          ? Padding(
              padding: const EdgeInsets.all(AgroEspacio.l),
              child: PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudo cargar la ficha',
                texto: _error!,
                accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
              ),
            )
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_local) ...[
                                const AvisoFichaLocal(),
                                const SizedBox(height: AgroEspacio.m),
                              ],
                              CabeceraFoto(
                                api: _api,
                                animal: d.animal,
                                alCambiar: puedeEscribir && activo && !_local ? _cambiarFoto : null,
                              ),
                              const SizedBox(height: AgroEspacio.m),
                              _Ficha(detalle: d, alAbrir: _abrirOtro),
                              const SizedBox(height: AgroEspacio.m),
                              _Indicadores(detalle: d),
                              if (puedeEscribir && activo && d.animal.esBovino && !_local)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: _pesoPorFoto,
                                    icon: const Icon(Icons.add_a_photo_outlined),
                                    label: const Text('Estimar peso con una foto'),
                                  ),
                                ),
                              const SizedBox(height: AgroEspacio.m),
                              _PanelSalud(
                                detalle: d,
                                alAplicar: puedeEscribir && activo ? _aplicarMedicamento : null,
                                alRevisar: puedeEscribir && activo ? () => _registrarEvento(TipoEvento.revision) : null,
                              ),
                              if (widget.sesion.perfil!.rol.gestionaEstablecimientos && !_local) ...[
                                const SizedBox(height: AgroEspacio.m),
                                // La clave cambia con cada evento (un pesaje cambia el valor): se recalcula.
                                PanelEconomia(
                                  key: ValueKey('economia-${d.eventos.length}'),
                                  api: _api,
                                  animal: d.animal,
                                  origen: d.origen,
                                ),
                              ],
                              const SizedBox(height: AgroEspacio.m),
                              _CurvaPeso(eventos: d.eventos),
                              const SizedBox(height: AgroEspacio.l),
                              Text('Historial', style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: AgroEspacio.s),
                              for (final p in _offline.deAnimal(widget.animalId))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                                  child: _FilaPendiente(p),
                                ),
                              for (final e in d.eventos)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                                  child: _FilaEvento(
                                    evento: e,
                                    alAnular: puedeEscribir && _anulable(e) ? () => _anular(e) : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  bool _anulable(Evento e) =>
      !e.anulado && e.tipo != TipoEvento.anulacion && e.tipo != TipoEvento.nacimiento && e.tipo != TipoEvento.ingreso;
}

/// Aviso de la ficha armada sin señal con el alta en cola.
class AvisoFichaLocal extends StatelessWidget {
  const AvisoFichaLocal({super.key});

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Row(children: [
        Icon(Icons.cloud_upload_outlined, color: esquema.onSurfaceVariant),
        const SizedBox(width: AgroEspacio.m),
        Expanded(
          child: Text(
            'Ficha sin enviar: el alta está en el teléfono. Lo que registres queda en cola detrás del alta '
            'y se envía con ella.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ]),
    );
  }
}

class _Ficha extends StatelessWidget {
  const _Ficha({required this.detalle, required this.alAbrir});

  final AnimalDetalle detalle;
  final ValueChanged<String> alAbrir;

  @override
  Widget build(BuildContext context) {
    final a = detalle.animal;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return PanelVidrio(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: esquema.primary.withValues(alpha: 0.12),
                child: Icon(a.sexo.icono, size: 28, color: esquema.primary, semanticLabel: a.sexo.etiqueta),
              ),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.identificacion, style: t.headlineSmall),
                    if (a.nombre != null) Text(a.nombre!, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
                  ],
                ),
              ),
              if (a.estado != EstadoAnimal.activo)
                Etiqueta(
                  '${a.estado.etiqueta}${detalle.fechaBaja == null ? '' : ' · ${formatearFecha(detalle.fechaBaja!)}'}',
                  color: esquema.error,
                )
              else if (a.categoria != null)
                Etiqueta(a.categoria!),
            ],
          ),
          const SizedBox(height: AgroEspacio.l),
          Wrap(
            spacing: AgroEspacio.xl,
            runSpacing: AgroEspacio.m,
            children: [
              _Dato('Sexo', a.sexo.etiqueta),
              _Dato('Raza', a.raza?.nombre ?? '—'),
              _Dato('Edad', a.edadMeses == null ? 'Sin fecha de nacimiento' : formatearEdad(a.edadMeses!)),
              if (detalle.fechaNacimiento != null) _Dato('Nacimiento', formatearFecha(detalle.fechaNacimiento!)),
              _Dato('Rodeo', a.rodeo?.nombre ?? 'Sin rodeo'),
              _Dato('Origen', detalle.origen.etiqueta),
              if (detalle.madre != null)
                _Dato('Madre', detalle.madre!.titulo, alTocar: () => alAbrir(detalle.madre!.id)),
              if (detalle.padre != null)
                _Dato('Padre', detalle.padre!.titulo, alTocar: () => alAbrir(detalle.padre!.id)),
              if (detalle.amamantando != null)
                _Dato('Amamantando', '${detalle.amamantando!.titulo} · ${detalle.diasAmamantando} días',
                    alTocar: () => alAbrir(detalle.amamantando!.id)),
            ],
          ),
          if (detalle.comoPadre != null) ...[
            const SizedBox(height: AgroEspacio.m),
            Text('Como reproductor', style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Text(
              '${detalle.comoPadre!.servicios} ${detalle.comoPadre!.servicios == 1 ? 'servicio' : 'servicios'} · '
              '${detalle.comoPadre!.crias} ${detalle.comoPadre!.crias == 1 ? 'cría' : 'crías'} como padre',
              style: t.bodyLarge,
            ),
            if (detalle.comoPadre!.ultimasCrias.isNotEmpty) ...[
              const SizedBox(height: AgroEspacio.xs),
              Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                for (final c in detalle.comoPadre!.ultimasCrias)
                  ActionChip(label: Text(c.titulo), onPressed: () => alAbrir(c.id), avatar: const Icon(Icons.pets, size: 16)),
              ]),
            ],
          ],
          if (detalle.reproduccion != null) _PanelReproduccion(detalle.reproduccion!),
          if (detalle.crias.isNotEmpty) ...[
            const SizedBox(height: AgroEspacio.m),
            Text('Crías', style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Wrap(
              spacing: AgroEspacio.s,
              runSpacing: AgroEspacio.s,
              children: [
                for (final c in detalle.crias)
                  ActionChip(label: Text(c.titulo), onPressed: () => alAbrir(c.id), avatar: const Icon(Icons.pets, size: 16)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Ciclo de la hembra: parto probable, camada al pie y, en cerdas, los índices de la granja.
class _PanelReproduccion extends StatelessWidget {
  const _PanelReproduccion(this.r);

  final Reproduccion r;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    String dec(double v) => formatearNumero(v, decimales: 1);
    final ciclo = <Widget>[
      if (r.partoProbable != null)
        _Dato('Parto probable', '${formatearFecha(r.partoProbable!)} · ${r.diasGestacion} días de gestación'),
      if (r.celosServidos > 1) _Dato('Repeticiones', '${r.celosServidos - 1}'),
      if (r.camadaAlPie != null) _Dato('Camada al pie', '${r.camadaAlPie} lechones · ${r.diasLactancia} días'),
      if (r.diasDesdeDestete != null) _Dato('Sin servir desde el destete', '${r.diasDesdeDestete} días'),
    ];
    final indices = <Widget>[
      if (r.promedioNacidosVivos != null)
        _Dato('Nacidos vivos por parto',
            '${dec(r.promedioNacidosVivos!)} de ${dec(r.promedioNacidosTotales ?? r.promedioNacidosVivos!)}'),
      if (r.promedioDestetados != null) _Dato('Destetados por parto', dec(r.promedioDestetados!)),
      if (r.mortalidadLactanciaPct != null) _Dato('Mortalidad en lactancia', '${dec(r.mortalidadLactanciaPct!)} %'),
      if (r.intervaloPartosDias != null) _Dato('Intervalo entre partos', '${r.intervaloPartosDias} días'),
      if (r.destetadosPorAnio != null) _Dato('Destetados por año', dec(r.destetadosPorAnio!)),
      if (r.intervaloDesteteServicio != null)
        _Dato('Destete a servicio', '${r.intervaloDesteteServicio} días'),
    ];
    if (ciclo.isEmpty && indices.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AgroEspacio.m),
        Text('Reproducción', style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
        const SizedBox(height: AgroEspacio.xs),
        Wrap(spacing: AgroEspacio.xl, runSpacing: AgroEspacio.m, children: [...ciclo, ...indices]),
      ],
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor, {this.alTocar});

  final String etiqueta;
  final String valor;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(etiqueta, style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(valor,
            style: t.bodyLarge?.copyWith(
              color: alTocar == null ? null : esquema.primary,
              decoration: alTocar == null ? null : TextDecoration.underline,
            )),
      ],
    );
    return alTocar == null ? contenido : InkWell(onTap: alTocar, child: contenido);
  }
}

/// Registro hecho sin señal que todavía no llegó al servidor (no cuenta en peso ni estado).
class _FilaPendiente extends StatelessWidget {
  const _FilaPendiente(this.p);

  final Pendiente p;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.all(AgroEspacio.m),
        child: Row(
          children: [
            Icon(p.rechazado ? Icons.error_outline : Icons.cloud_upload_outlined,
                color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.descripcion, style: t.bodyMedium),
                  Text(
                    p.rechazado ? 'No aceptado: ${p.error}' : 'Guardado en el teléfono · se enviará al volver la señal',
                    style: t.bodySmall?.copyWith(color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Indicadores extends StatelessWidget {
  const _Indicadores({required this.detalle});

  final AnimalDetalle detalle;

  @override
  Widget build(BuildContext context) {
    final a = detalle.animal;
    final gdp = detalle.gdpKgDia;
    final tarjetas = <Widget>[
      _Indicador(
        etiqueta: 'Peso actual',
        valor: a.pesoActualKg == null ? '—' : '${formatearNumero(a.pesoActualKg!)} kg',
        nota: a.fechaUltimoPeso == null ? 'Sin pesadas' : formatearFecha(a.fechaUltimoPeso!),
      ),
      _Indicador(
        etiqueta: 'Ganancia diaria',
        valor: gdp == null ? '—' : '${gdp >= 0 ? '+' : ''}${formatearNumero(gdp, decimales: 3)} kg/día',
        nota: gdp == null ? 'Requiere 2 pesadas' : 'Entre las dos últimas pesadas',
      ),
      if (a.sexo == Sexo.h) ...[
        _Indicador(
          etiqueta: 'Reproducción',
          valor: a.estadoReproductivo?.etiqueta ?? '—',
          nota: detalle.numeroPartos == 0
              ? 'Sin partos'
              : '${detalle.numeroPartos} ${detalle.numeroPartos == 1 ? 'parto' : 'partos'}'
                  '${detalle.fechaUltimoParto == null ? '' : ' · último ${formatearFecha(detalle.fechaUltimoParto!)}'}',
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final columnas = c.maxWidth > 560 ? tarjetas.length : 1;
        if (columnas == 1) {
          return Column(children: [
            for (final w in tarjetas) Padding(padding: const EdgeInsets.only(bottom: AgroEspacio.s), child: w),
          ]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < tarjetas.length; i++) ...[
              if (i > 0) const SizedBox(width: AgroEspacio.s),
              Expanded(child: tarjetas[i]),
            ],
          ],
        );
      },
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({required this.etiqueta, required this.valor, required this.nota});

  final String etiqueta;
  final String valor;
  final String nota;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.all(AgroEspacio.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta, style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Text(valor, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            Text(nota, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _FilaEvento extends StatelessWidget {
  const _FilaEvento({required this.evento, this.alAnular});

  final Evento evento;
  final VoidCallback? alAnular;

  @override
  Widget build(BuildContext context) {
    final e = evento;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final tachado = e.anulado ? TextDecoration.lineThrough : null;
    final atenuado = e.anulado ? esquema.onSurfaceVariant : null;
    final detalle = describirEvento(e);

    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.m, 10, AgroEspacio.xs, 10),
        child: Row(
          children: [
            Icon(e.tipo.icono, color: e.anulado ? esquema.onSurfaceVariant : esquema.primary),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(e.tipo.etiqueta,
                            style: t.titleSmall?.copyWith(decoration: tachado, color: atenuado)),
                      ),
                      if (e.anulado) ...[
                        const SizedBox(width: AgroEspacio.s),
                        Text('Anulado', style: t.labelSmall?.copyWith(color: esquema.error)),
                      ],
                    ],
                  ),
                  if (detalle.isNotEmpty)
                    Text(detalle, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant, decoration: tachado)),
                ],
              ),
            ),
            Text(formatearFecha(e.fecha), style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            if (alAnular != null)
              PopupMenuButton<void>(
                tooltip: 'Opciones del evento',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                itemBuilder: (_) => [PopupMenuItem(onTap: alAnular, child: const Text('Anular evento'))],
              )
            else
              const SizedBox(width: AgroEspacio.m),
          ],
        ),
      ),
    );
  }
}

/// Salud del animal: retiro, condición corporal, apetito, última revisión y próximas dosis.
class _PanelSalud extends StatelessWidget {
  const _PanelSalud({required this.detalle, this.alAplicar, this.alRevisar});

  final AnimalDetalle detalle;
  final VoidCallback? alAplicar;
  final VoidCallback? alRevisar;

  @override
  Widget build(BuildContext context) {
    final s = detalle.salud;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final enRetiro = s.retiroCarneHasta != null || s.retiroLecheHasta != null;

    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En teléfonos angostos los botones bajan a otra línea en vez de desbordar.
          Wrap(
            spacing: AgroEspacio.s,
            runSpacing: AgroEspacio.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AgroEspacio.m),
                child: Text('Salud', style: t.titleMedium),
              ),
              Wrap(spacing: AgroEspacio.xs, children: [
                if (alRevisar != null)
                  TextButton.icon(
                    onPressed: alRevisar,
                    icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                    label: const Text('Revisión'),
                  ),
                if (alAplicar != null)
                  FilledButton.tonalIcon(
                    onPressed: alAplicar,
                    // El tema da ancho completo a los FilledButton; dentro de una fila va compacto.
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
                    icon: const Icon(Icons.vaccines_outlined, size: 18),
                    label: const Text('Aplicar medicamento'),
                  ),
              ]),
            ],
          ),
          const SizedBox(height: AgroEspacio.s),
          if (enRetiro)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: AgroEspacio.s),
              padding: const EdgeInsets.all(AgroEspacio.s + 4),
              decoration: BoxDecoration(
                color: esquema.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
                border: Border.all(color: esquema.error.withValues(alpha: 0.3)),
              ),
              child: Row(children: [
                Icon(Icons.timer_outlined, color: esquema.error, size: 20),
                const SizedBox(width: AgroEspacio.s),
                Expanded(
                  child: Text(
                    [
                      if (s.retiroCarneHasta != null) 'No vender para consumo hasta el ${formatearFecha(s.retiroCarneHasta!)}',
                      if (s.retiroLecheHasta != null) 'leche fuera hasta el ${formatearFecha(s.retiroLecheHasta!)}',
                    ].join(' · '),
                    style: t.bodyMedium?.copyWith(color: esquema.error),
                  ),
                ),
              ]),
            ),
          Wrap(
            spacing: AgroEspacio.xl,
            runSpacing: AgroEspacio.m,
            children: [
              _Dato('Condición corporal',
                  s.condicionCorporal == null
                      ? 'Sin revisar'
                      : '${formatearNumero(s.condicionCorporal!, decimales: 2)} de 5'),
              _Dato('Apetito', s.apetito?.etiqueta ?? '—'),
              _Dato('Última revisión', s.fechaUltimaRevision == null ? 'Nunca' : formatearFecha(s.fechaUltimaRevision!)),
            ],
          ),
          if (s.proximasDosis.isNotEmpty) ...[
            const SizedBox(height: AgroEspacio.m),
            Text('Próximas dosis', style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
              for (final p in s.proximasDosis)
                Etiqueta(
                  '${p.producto} · ${p.vencida ? 'vencida ' : ''}${formatearFecha(p.fecha)}',
                  icono: p.tipo.icono,
                  color: p.vencida ? esquema.error : null,
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Un pesaje válido con su cambio respecto al anterior.
class _Pesaje {
  _Pesaje(this.fecha, this.peso, this.anterior);

  final DateTime fecha;
  final double peso;
  final _Pesaje? anterior;

  int? get dias => anterior == null ? null : (fecha.difference(anterior!.fecha).inHours / 24).round();
  double? get cambio => anterior == null ? null : peso - anterior!.peso;
  double? get gdp => (dias == null || dias! < 1) ? null : cambio! / dias!;
}

/// Curva de peso del animal (todos los pesajes no anulados) + tabla equivalente.
class _CurvaPeso extends StatefulWidget {
  const _CurvaPeso({required this.eventos});

  final List<Evento> eventos;

  @override
  State<_CurvaPeso> createState() => _CurvaPesoState();
}

class _CurvaPesoState extends State<_CurvaPeso> {
  bool _tabla = false;

  List<_Pesaje> get _pesajes {
    final validos = widget.eventos.where((e) => e.pesoKg != null && !e.anulado).toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));
    final lista = <_Pesaje>[];
    for (final e in validos) {
      lista.add(_Pesaje(e.fecha, e.pesoKg!, lista.isEmpty ? null : lista.last));
    }
    return lista;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final pesajes = _pesajes;
    if (pesajes.length < 2) {
      return FilaTranslucida(
        child: Padding(
          padding: const EdgeInsets.all(AgroEspacio.m),
          child: Row(children: [
            Icon(Icons.show_chart_rounded, color: esquema.onSurfaceVariant),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: Text(
                pesajes.isEmpty
                    ? 'Sin pesajes todavía. Registra una pesada para empezar la curva de peso.'
                    : 'Con un pesaje más se dibuja la curva de peso y se calcula la ganancia diaria.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
              ),
            ),
          ]),
        ),
      );
    }

    final inicio = pesajes.first.fecha;
    double x(DateTime d) => d.difference(inicio).inHours / 24;
    final total = x(pesajes.last.fecha);
    final marcas = [for (var k = 0; k <= 4; k++) total * k / 4];
    String fechaDeX(double dias) => formatearFecha(inicio.add(Duration(hours: (dias * 24).round())));

    List<String> tooltip(int i) {
      final p = pesajes[i];
      return [
        formatearFecha(p.fecha),
        'Peso ${formatearNumero(p.peso)} kg',
        if (p.cambio != null)
          '${p.cambio! >= 0 ? '+' : ''}${formatearNumero(p.cambio!)} kg en ${p.dias} días',
        if (p.gdp != null) 'GDP ${p.gdp! >= 0 ? '+' : ''}${formatearNumero(p.gdp!, decimales: 3)} kg/día',
      ];
    }

    return PanelVidrio(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.m, AgroEspacio.m, AgroEspacio.m, AgroEspacio.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Curva de peso', style: t.titleMedium),
                    Text('${pesajes.length} pesajes · kg',
                        style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => setState(() => _tabla = !_tabla),
                icon: Icon(_tabla ? Icons.show_chart_rounded : Icons.table_rows_outlined, size: 18),
                label: Text(_tabla ? 'Gráfica' : 'Tabla'),
              ),
            ],
          ),
          const SizedBox(height: AgroEspacio.s),
          if (_tabla)
            _tablaPesajes(pesajes)
          else
            GraficaLinea(
              puntos: [for (final p in pesajes) PuntoGrafica(x(p.fecha), p.peso)],
              xMin: 0,
              xMax: total,
              etiquetaX: fechaDeX,
              marcasX: marcas,
              formatearValor: (v) => formatearNumero(v, decimales: 0),
              tooltip: tooltip,
              descripcion: 'Curva de peso con ${pesajes.length} pesajes, de '
                  '${formatearNumero(pesajes.first.peso)} a ${formatearNumero(pesajes.last.peso)} kilos. '
                  'Usa las flechas izquierda y derecha para recorrer los pesajes, o la vista de tabla.',
            ),
        ],
      ),
    );
  }

  Widget _tablaPesajes(List<_Pesaje> pesajes) {
    final numeros = Theme.of(context).textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    String signo(double v, int d) => '${v >= 0 ? '+' : ''}${formatearNumero(v, decimales: d)}';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Fecha')),
          DataColumn(label: Text('Peso (kg)'), numeric: true),
          DataColumn(label: Text('Cambio (kg)'), numeric: true),
          DataColumn(label: Text('Días'), numeric: true),
          DataColumn(label: Text('GDP (kg/día)'), numeric: true),
        ],
        rows: [
          for (final p in pesajes.reversed)
            DataRow(cells: [
              DataCell(Text(formatearFecha(p.fecha))),
              DataCell(Text(formatearNumero(p.peso), style: numeros)),
              DataCell(Text(p.cambio == null ? '—' : signo(p.cambio!, 1), style: numeros)),
              DataCell(Text(p.dias == null ? '—' : '${p.dias}', style: numeros)),
              DataCell(Text(p.gdp == null ? '—' : signo(p.gdp!, 3), style: numeros)),
            ]),
        ],
      ),
    );
  }
}

/// Resumen legible de los datos de un evento.
String describirEvento(Evento e) {
  final d = e.datos;
  final partes = <String>[
    if (e.pesoKg != null)
      d['metodo'] == 'FOTO'
          ? '≈ ${formatearNumero(e.pesoKg!)} kg por foto'
              '${d['pesoMinKg'] == null ? '' : ' (${formatearNumero(d['pesoMinKg'] as num, decimales: 0)}–'
                  '${formatearNumero(d['pesoMaxKg'] as num, decimales: 0)})'}'
          : '${formatearNumero(e.pesoKg!)} kg',
    if (d['resultado'] == 'PRENADA') 'Preñada',
    if (d['resultado'] == 'VACIA') 'Vacía',
    if (d['mesesGestacion'] != null) '${d['mesesGestacion']} meses de gestación',
    if (d['tipoServicio'] == 'IA') 'Inseminación artificial',
    if (d['tipoServicio'] == 'MONTA') 'Monta natural',
    if (d['toro'] != null) 'Padre: ${d['toro']}',
    if (d['origen'] == 'COMPRA') 'Compra',
    if (d['origen'] == 'INVENTARIO_INICIAL') 'Inventario inicial',
    if (d['partosPrevios'] != null) '${d['partosPrevios']} partos previos',
    if (d['fincaDestino'] != null) 'De ${d['fincaOrigen'] ?? '¿?'} a ${d['fincaDestino']}',
    if (d['precioUsd'] != null) 'USD ${formatearNumero(d['precioUsd'] as num, decimales: 2)}',
    if (d['comprador'] != null) '${d['comprador']}',
    if (d['guiaMovilizacion'] != null) 'Guía ${d['guiaMovilizacion']}',
    if (d['causa'] != null) '${d['causa']}',
    if (d['motivo'] != null) '${d['motivo']}',
    if (d['criaId'] != null) 'Con cría registrada',
    // Cerdas: camada
    if (d['nacidosVivos'] != null) '${d['nacidosVivos']} vivos',
    if (d['nacidosMuertos'] != null && d['nacidosMuertos'] != 0) '${d['nacidosMuertos']} muertos',
    if (d['momificados'] != null && d['momificados'] != 0) '${d['momificados']} momificados',
    if (d['pesoCamadaKg'] != null) 'camada ${formatearNumero(d['pesoCamadaKg'] as num)} kg',
    if (d['destetados'] != null) '${d['destetados']} destetados',
    if (d['pesoPromedioKg'] != null) 'promedio ${formatearNumero(d['pesoPromedioKg'] as num)} kg',
    if (d['loteCodigo'] != null)
      d['precioUsd'] != null ? 'vendidos (lote ${d['loteCodigo']})' : 'al lote ${d['loteCodigo']}',
    // Sanidad
    if (d['producto'] != null) '${d['producto']}',
    if (d['dosis'] != null) '${formatearNumero(d['dosis'] as num, decimales: 2)} ${d['unidad'] ?? ''}'.trim(),
    if (d['retiroCarneHasta'] != null) 'retiro carne hasta ${formatearFecha(DateTime.parse(d['retiroCarneHasta'] as String))}',
    if (d['proximaDosis'] != null) 'próxima ${formatearFecha(DateTime.parse(d['proximaDosis'] as String))}',
    if (d['diagnostico'] != null) '${d['diagnostico']}',
    if (d['condicionCorporal'] != null) 'CC ${formatearNumero(d['condicionCorporal'] as num, decimales: 2)}',
    if (d['apetito'] != null) Apetito.desde(d['apetito'] as String)!.etiqueta,
    if (d['temperatura'] != null) '${formatearNumero(d['temperatura'] as num)} °C',
    if (d['veterinario'] != null) '${d['veterinario']}',
    if (e.observacion != null && e.observacion!.isNotEmpty) e.observacion!,
  ];
  return partes.join(' · ');
}
