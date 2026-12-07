import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/offline.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tarjeta_indicador.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../offline/barra_sincronizacion.dart';
import 'editor_potrero_page.dart';
import 'mapa.dart';
import 'modelos.dart';
import 'potreros_page.dart';

/// Ficha de un potrero: quién está, cuánto descansó, historial de pastoreo y agua.
class PotreroPage extends StatefulWidget {
  const PotreroPage({super.key, required this.sesion, required this.establecimiento, required this.potreroId});

  final Sesion sesion;
  final Establecimiento establecimiento;
  final String potreroId;

  @override
  State<PotreroPage> createState() => _PotreroPageState();
}

class _PotreroPageState extends State<PotreroPage> {
  late Future<PotreroDetalle> _carga = _cargar();

  ApiClient get _api => widget.sesion.api;

  Future<PotreroDetalle> _cargar() async =>
      PotreroDetalle.desdeJson(await _api.leer('/api/potreros/${widget.potreroId}') as Map<String, dynamic>);

  Future<PanelPastoreo> _panel() async => PanelPastoreo.desdeJson(
      await _api.leer('/api/establecimientos/${widget.establecimiento.id}/pastoreo') as Map<String, dynamic>);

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

  Future<void> _conPanel(Future<Object?> Function(PanelPastoreo panel) accion) async {
    try {
      final panel = await _panel();
      if (!mounted) return;
      final r = await accion(panel);
      if (r != null && mounted) _recargar();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  Future<void> _editar(PotreroDetalle d) => _conPanel((panel) => Navigator.of(context).push(
        MaterialPageRoute<PanelPastoreo>(
          builder: (_) => EditorPotreroPage(
            api: _api,
            establecimientoId: widget.establecimiento.id,
            panel: panel,
            potrero: d.potrero,
          ),
        ),
      ));

  Future<void> _meterRodeo(PotreroDetalle d) => _conPanel((panel) => showModalBottomSheet<PanelPastoreo>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 600),
        builder: (_) => MoverRodeoSheet(
          api: _api,
          establecimientoId: widget.establecimiento.id,
          panel: panel,
          destino: panel.potrero(d.potrero.id),
        ),
      ));

  Future<void> _darDeBaja(PotreroDetalle d) async {
    final p = d.potrero;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.activo ? '¿Dar de baja ${p.nombre}?' : '¿Reactivar ${p.nombre}?'),
        content: Text(p.activo
            ? 'Deja de aparecer en el mapa y no se le pueden meter animales. El historial se conserva.'
            : 'Vuelve a aparecer en el mapa y en los movimientos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(p.activo ? 'Dar de baja' : 'Reactivar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.put('/api/potreros/${p.id}', {
        'nombre': p.nombre,
        if (p.tieneMapa) 'vertices': [for (final v in p.vertices!) [v.latitude, v.longitude]],
        if (!p.tieneMapa) 'superficieHa': ?p.superficieHa,
        'pasto': ?p.pasto,
        'descansoObjetivoDias': p.descansoObjetivoDias,
        'activo': !p.activo,
      });
      if (mounted) _recargar();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  Future<void> _anular(Ocupante o) async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Anular la entrada de ${o.rodeo}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Úsalo si se cargó por error. Si el rodeo venía de otro potrero, vuelve a quedar allí.'),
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
      final r = await _api.enviarConCola(
        '/api/pastoreo/${o.registroId}/anular',
        {if (texto.isNotEmpty) 'motivo': texto},
        descripcion: 'Anular entrada de ${o.rodeo}',
        animalId: clavePastoreo(widget.establecimiento.id),
      );
      if (!mounted) return;
      if (r is EnCola) avisarEnCola(context);
      _recargar();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    return FutureBuilder<PotreroDetalle>(
      future: _carga,
      builder: (context, snap) {
        final d = snap.data;
        return PantallaHierbas(
          titulo: d?.potrero.nombre ?? 'Potrero',
          subtitulo: d == null || d.potrero.detalle.isEmpty ? widget.establecimiento.nombre : d.potrero.detalle,
          acciones: d == null || !puedeEscribir
              ? null
              : [
                  IconButton(tooltip: 'Editar', icon: const Icon(Icons.edit_outlined), onPressed: () => _editar(d)),
                  IconButton(
                    tooltip: d.potrero.activo ? 'Dar de baja' : 'Reactivar',
                    icon: Icon(d.potrero.activo ? Icons.block_rounded : Icons.restore_rounded),
                    onPressed: () => _darDeBaja(d),
                  ),
                ],
          botonFlotante: d != null && d.potrero.activo && puedeEscribir
              ? FloatingActionButton.extended(
                  onPressed: () => _meterRodeo(d),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Meter rodeo'),
                )
              : null,
          cuerpo: switch (snap) {
            _ when snap.connectionState != ConnectionState.done => const Center(child: CircularProgressIndicator()),
            _ when snap.hasError => ListView(padding: const EdgeInsets.all(AgroEspacio.l), children: [
                PanelEstado(
                  icono: Icons.cloud_off_outlined,
                  titulo: 'No se pudo cargar el potrero',
                  texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                  accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                ),
              ]),
            _ => RefreshIndicator(
                onRefresh: _recargar,
                child: _Contenido(d: d!, alAnular: puedeEscribir ? _anular : null),
              ),
          },
        );
      },
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({required this.d, required this.alAnular});

  final PotreroDetalle d;
  final ValueChanged<Ocupante>? alAnular;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final p = d.potrero;
    const sep = SizedBox(height: AgroEspacio.s);

    Widget titulo(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.xs, AgroEspacio.l, 0, AgroEspacio.s),
          child: Text(texto, style: t.titleMedium),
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
              Row(children: [
                Icon(p.estado.icono, color: esquema.primary),
                const SizedBox(width: AgroEspacio.s),
                Text(p.estado.etiqueta, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: AgroEspacio.xs),
              Text(p.situacion, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
              if (p.observacion != null) ...[
                const SizedBox(height: AgroEspacio.s),
                Text(p.observacion!, style: t.bodySmall),
              ],
              if (p.avisoSuperposicion != null) ...[
                const SizedBox(height: AgroEspacio.s),
                MensajeError('${p.avisoSuperposicion}. Revisa los dos dibujos: la superficie y la carga '
                    'cuentan la parte común dos veces.'),
              ],
            ],
          ),
        ),
        if (p.tieneMapa) ...[
          const SizedBox(height: AgroEspacio.m),
          MarcoMapa(
            alto: 220,
            child: MapaPotreros(potreros: [p], fuentes: d.fuentes, encuadre: p.vertices, seleccionado: p.id),
          ),
        ],
        const SizedBox(height: AgroEspacio.m),
        FilaTarjetas(tarjetas: [
          TarjetaIndicador(
            etiqueta: 'Carga',
            valor: p.cargaUaHa == null ? '—' : '${formatearNumero(p.cargaUaHa!, decimales: 2)} UA/ha',
            nota: p.cargaUaHa == null
                ? (p.superficieHa == null ? 'Falta la superficie' : 'Sin animales ahora')
                : 'Unidad animal = 450 kg',
          ),
          TarjetaIndicador(
            etiqueta: 'Ocupación promedio',
            valor: d.promedioOcupacionDias == null ? '—' : '${d.promedioOcupacionDias} días',
            nota: 'Por entrada de rodeo',
          ),
          TarjetaIndicador(
            etiqueta: 'Descanso promedio',
            valor: d.promedioDescansoDias == null ? '—' : '${d.promedioDescansoDias} días',
            nota: 'Objetivo: ${p.descansoObjetivoDias} días',
          ),
        ]),
        if (p.ocupantes.isNotEmpty) ...[
          titulo('Ahora'),
          for (final o in p.ocupantes) ...[
            FilaTranslucida(
              child: ListTile(
                leading: Icon(Icons.groups_2_outlined, color: esquema.primary),
                title: Text(o.rodeo),
                subtitle: Text('${o.cabezas} cabezas · ${formatearNumero(o.ua)} UA · desde el ${formatearFecha(o.desde)}'),
                trailing: alAnular == null
                    ? null
                    : IconButton(
                        tooltip: 'Anular esta entrada',
                        icon: const Icon(Icons.undo_rounded),
                        onPressed: () => alAnular!(o),
                      ),
              ),
            ),
            sep,
          ],
        ],
        if (d.fuentes.isNotEmpty) ...[
          titulo('Agua'),
          for (final f in d.fuentes) ...[
            FilaTranslucida(
              child: ListTile(
                leading: Icon(Icons.water_drop_outlined, color: f.estado.problema ? esquema.error : esquema.primary),
                title: Text(f.nombre),
                subtitle: Text('${f.tipo.etiqueta} · ${f.estado.etiqueta}'),
              ),
            ),
            sep,
          ],
        ],
        titulo('Historial de pastoreo'),
        if (d.historial.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.xs),
            child: Text('Ningún rodeo ha pasado por aquí todavía.',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ),
        for (final r in d.historial) ...[
          FilaTranslucida(
            child: ListTile(
              title: Text(r.rodeo,
                  style: r.anulado ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
              subtitle: Text([
                r.salida == null
                    ? 'Desde el ${formatearFecha(r.entrada)}'
                    : '${formatearFecha(r.entrada)} – ${formatearFecha(r.salida!)}',
                '${r.dias} ${r.dias == 1 ? 'día' : 'días'}',
                '${r.cabezas} cabezas',
                if (r.anulado) 'anulado${r.motivoAnulacion == null ? '' : ': ${r.motivoAnulacion}'}',
              ].join(' · ')),
              trailing: r.salida == null && !r.anulado ? Etiqueta('Ahora', color: esquema.primary) : null,
            ),
          ),
          sep,
        ],
      ],
    );
  }
}
