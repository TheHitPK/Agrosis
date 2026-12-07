import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'mapa.dart';
import 'modelos.dart';
import 'recorrido_gps.dart';

/// Pantalla para marcar la cerca caminándola con el GPS del teléfono. Devuelve
/// los vértices del borde (o null si se descarta).
class RecorridoGpsPage extends StatefulWidget {
  const RecorridoGpsPage({super.key, required this.panel, this.potreroId, this.fuente = gpsDelTelefono});

  final PanelPastoreo panel;

  /// El potrero que se está editando (no se dibuja de fondo).
  final String? potreroId;
  final FuenteGps fuente;

  @override
  State<RecorridoGpsPage> createState() => _RecorridoGpsPageState();
}

class _RecorridoGpsPageState extends State<RecorridoGpsPage> {
  final _recorrido = Recorrido();
  final _mapa = MapController();
  StreamSubscription<PuntoGps>? _sub;
  LatLng? _aqui;
  bool _pausado = false;
  bool _esperando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _escuchar();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _escuchar() {
    _sub?.cancel();
    setState(() {
      _error = null;
      _esperando = true;
    });
    _sub = widget.fuente().listen(
      (lectura) {
        if (!mounted) return;
        setState(() {
          _esperando = false;
          _aqui = lectura.punto;
          if (_pausado) {
            _recorrido.ultimaPrecisionM = lectura.precisionM;
          } else {
            _recorrido.agregar(lectura);
          }
        });
        _centrar(lectura.punto);
      },
      onError: (Object e) {
        if (mounted) {
          setState(() => _error = e is ErrorGps ? e.mensaje : 'No se pudo leer el GPS del teléfono');
        }
      },
    );
  }

  void _centrar(LatLng p) {
    try {
      _mapa.move(p, math.max(_mapa.camera.zoom, 17));
    } catch (_) {
      // El mapa todavía no se dibujó.
    }
  }

  Future<void> _terminar() async {
    final lejos = _recorrido.alInicioM ?? 0;
    if (!_recorrido.cerrado && lejos > Recorrido.cierreM) {
      final seguir = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Todavía no volviste al inicio'),
          content: Text('Estás a ${formatearNumero(lejos, decimales: 0)} m del punto de partida. '
              'El borde se cerrará en línea recta hasta ahí.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir caminando')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terminar')),
          ],
        ),
      );
      if (seguir != true || !mounted) return;
    }
    Navigator.of(context).pop(_recorrido.borde());
  }

  Future<void> _salir() async {
    final descartar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar el recorrido?'),
        content: const Text('Se pierde lo caminado y el potrero queda como estaba.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Descartar')),
        ],
      ),
    );
    if (descartar == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final r = _recorrido;
    final puntos = r.puntos;
    final precision = r.ultimaPrecisionM;
    final senalDebil = precision != null && precision > Recorrido.precisionMaximaM;
    final otros = widget.panel.potreros.where((p) => p.id != widget.potreroId).toList();
    final ha = puntos.length >= 3 ? hectareasAproximadas(puntos) : null;

    final String estado;
    if (_error != null) {
      estado = 'Sin GPS';
    } else if (_esperando) {
      estado = 'Buscando la señal del GPS…';
    } else if (_pausado) {
      estado = 'En pausa: camina hasta la cerca y toca Seguir';
    } else if (senalDebil) {
      estado = 'Señal débil (± ${formatearNumero(precision, decimales: 0)} m): espera en un lugar abierto';
    } else if (r.cerrado) {
      estado = 'Volviste al inicio: ya puedes terminar';
    } else if (puntos.isEmpty) {
      estado = 'Listo: empieza a caminar pegado a la cerca';
    } else {
      estado = 'Marcando… sigue la cerca hasta volver al inicio';
    }

    return PopScope(
      canPop: puntos.isEmpty,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _salir();
      },
      child: PantallaHierbas(
        titulo: 'Caminar la cerca',
        cuerpo: ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
          children: [
            Text('Párate en una esquina y recorre la cerca por dentro, a pie, a caballo o en moto, '
                'hasta volver al punto de partida. Si te desvías, pausa o deshaz el último tramo.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.s),
            MarcoMapa(
              alto: 360,
              child: MapaPotreros(
                potreros: otros,
                fuentes: widget.panel.fuentes,
                centro: _aqui ?? widget.panel.centro,
                controlador: _mapa,
                capasExtra: [
                  if (puntos.length >= 2)
                    PolylineLayer(polylines: [
                      Polyline(points: puntos, color: esquema.primary, strokeWidth: 3),
                      if (puntos.length >= 3)
                        Polyline(
                          points: [puntos.last, puntos.first],
                          color: esquema.primary.withValues(alpha: 0.6),
                          strokeWidth: 2,
                          pattern: StrokePattern.dashed(segments: const [6, 6]),
                        ),
                    ]),
                  MarkerLayer(markers: [
                    if (puntos.isNotEmpty)
                      Marker(
                        point: puntos.first,
                        width: 22,
                        height: 22,
                        child: Tooltip(
                          message: 'Inicio',
                          child: Icon(Icons.flag_rounded, color: esquema.primary, size: 22),
                        ),
                      ),
                    if (_aqui != null)
                      Marker(
                        point: _aqui!,
                        width: 20,
                        height: 20,
                        child: Container(
                          decoration: BoxDecoration(
                            color: esquema.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: esquema.surface, width: 3),
                          ),
                        ),
                      ),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: AgroEspacio.s),
            Row(children: [
              Icon(
                r.cerrado ? Icons.check_circle_outline_rounded : Icons.gps_fixed_rounded,
                size: 20,
                color: senalDebil || _error != null ? esquema.error : esquema.primary,
              ),
              const SizedBox(width: AgroEspacio.s),
              Expanded(child: Text(estado, style: t.titleSmall)),
            ]),
            const SizedBox(height: AgroEspacio.s),
            Wrap(spacing: AgroEspacio.l, runSpacing: AgroEspacio.xs, children: [
              Text('Recorrido: ${formatearNumero(r.distanciaM, decimales: 0)} m', style: t.bodyMedium),
              Text('${puntos.length} ${puntos.length == 1 ? 'punto' : 'puntos'}', style: t.bodyMedium),
              if (ha != null) Text('≈ ${formatearNumero(ha, decimales: ha < 10 ? 2 : 1)} ha', style: t.bodyMedium),
              if (precision != null)
                Text('Precisión: ± ${formatearNumero(precision, decimales: 0)} m', style: t.bodyMedium),
            ]),
            if (_error != null) ...[
              const SizedBox(height: AgroEspacio.m),
              MensajeError(_error!),
              const SizedBox(height: AgroEspacio.s),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _escuchar,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar'),
                ),
              ),
            ],
            const SizedBox(height: AgroEspacio.m),
            Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
              OutlinedButton.icon(
                onPressed: _error != null ? null : () => setState(() => _pausado = !_pausado),
                icon: Icon(_pausado ? Icons.play_arrow_rounded : Icons.pause_rounded),
                label: Text(_pausado ? 'Seguir' : 'Pausar'),
              ),
              OutlinedButton.icon(
                onPressed: puntos.isEmpty ? null : () => setState(r.deshacer),
                icon: const Icon(Icons.undo_rounded),
                label: const Text('Deshacer 20 m'),
              ),
            ]),
            const SizedBox(height: AgroEspacio.l),
            FilledButton(
              onPressed: puntos.length >= 3 ? _terminar : null,
              child: const Text('Terminar'),
            ),
          ],
        ),
      ),
    );
  }
}
