import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../ui/tema.dart';
import 'modelos.dart';

/// Teselas del mapa base. Por defecto OpenStreetMap (uso liviano, con atribución).
/// En producción conviene un proveedor con clave y vista satelital para ver las
/// cercas: `--dart-define=MAPA_TESELAS=https://.../{z}/{x}/{y}.jpg` y `MAPA_ATRIBUCION`.
/// Los tests lo ponen en null (sin red).
abstract final class ConfigMapa {
  static String? urlTeselas = const String.fromEnvironment('MAPA_TESELAS',
      defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
  static String atribucion = const String.fromEnvironment('MAPA_ATRIBUCION', defaultValue: '© OpenStreetMap');
}

/// Centro de Venezuela, para cuando la finca no tiene ubicación ni potreros dibujados.
const centroVenezuela = LatLng(7.5, -66.5);

/// Mapa de la finca con los potreros coloreados por estado y las fuentes de agua.
/// Sin [alTocar], tocar un potrero llama a [alTocarPotrero]; con [alTocar], el
/// toque se entrega como coordenada (para dibujar o marcar un punto).
class MapaPotreros extends StatelessWidget {
  const MapaPotreros({
    super.key,
    required this.potreros,
    this.fuentes = const [],
    this.centro,
    this.seleccionado,
    this.alTocarPotrero,
    this.alTocar,
    this.capasExtra = const [],
    this.encuadre,
    this.controlador,
  });

  final List<Potrero> potreros;
  final List<FuenteAgua> fuentes;
  final LatLng? centro;
  final String? seleccionado;
  final ValueChanged<Potrero>? alTocarPotrero;
  final ValueChanged<LatLng>? alTocar;
  final List<Widget> capasExtra;

  /// Puntos que deben quedar a la vista al abrir (por defecto, todos los potreros).
  final List<LatLng>? encuadre;
  final MapController? controlador;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final conMapa = potreros.where((p) => p.activo && p.tieneMapa).toList();
    final puntos = encuadre ?? [for (final p in conMapa) ...p.vertices!];
    final url = ConfigMapa.urlTeselas;

    final opciones = MapOptions(
      initialCenter: centro ?? centroVenezuela,
      initialZoom: centro == null ? 6 : 15,
      initialCameraFit: puntos.length >= 2
          ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(puntos), padding: const EdgeInsets.all(32), maxZoom: 17)
          : null,
      maxZoom: 19,
      backgroundColor: esquema.surfaceContainerHighest,
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      onTap: (_, punto) {
        if (alTocar != null) {
          alTocar!(punto);
          return;
        }
        final tocado = conMapa.where((p) => puntoEnPoligono(punto, p.vertices!)).firstOrNull;
        if (tocado != null) alTocarPotrero?.call(tocado);
      },
    );

    return FlutterMap(
      mapController: controlador,
      options: opciones,
      children: [
        if (url != null) TileLayer(urlTemplate: url, userAgentPackageName: 'com.tuempresa.agro'),
        PolygonLayer(
          drawLabelsLast: true,
          polygons: [
            for (final p in conMapa)
              Polygon(
                points: p.vertices!,
                color: _relleno(p.estado, esquema),
                borderColor: p.id == seleccionado ? esquema.onSurface : esquema.primary,
                borderStrokeWidth: p.id == seleccionado ? 3 : 2,
                pattern: p.estado == EstadoPotrero.descanso
                    ? StrokePattern.dashed(segments: const [8, 6])
                    : const StrokePattern.solid(),
                label: p.nombre,
                labelStyle: TextStyle(
                  color: esquema.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  shadows: [Shadow(color: esquema.surface, blurRadius: 4)],
                ),
              ),
          ],
        ),
        MarkerLayer(markers: [
          for (final f in fuentes)
            if (f.punto != null)
              Marker(
                point: f.punto!,
                width: 28,
                height: 28,
                child: Tooltip(
                  message: '${f.nombre} · ${f.estado.etiqueta}',
                  child: Container(
                    decoration: BoxDecoration(
                      color: esquema.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: f.estado.problema ? esquema.error : esquema.primary, width: 2),
                    ),
                    child: Icon(
                      f.estado == EstadoFuente.seca ? Icons.format_color_reset_outlined : Icons.water_drop_outlined,
                      size: 16,
                      color: f.estado.problema ? esquema.error : esquema.primary,
                    ),
                  ),
                ),
              ),
        ]),
        ...capasExtra,
        if (url != null)
          SimpleAttributionLayer.singleLink(text: ConfigMapa.atribucion),
      ],
    );
  }

  /// Ocupado = relleno fuerte; listo o sin usar = suave; en descanso = casi vacío y borde punteado.
  /// El estado también va en texto en la lista: el color nunca es la única pista.
  static Color _relleno(EstadoPotrero e, ColorScheme esquema) => switch (e) {
        EstadoPotrero.ocupado => esquema.primary.withValues(alpha: 0.45),
        EstadoPotrero.listo || EstadoPotrero.sinUso => esquema.primary.withValues(alpha: 0.18),
        EstadoPotrero.descanso => esquema.onSurfaceVariant.withValues(alpha: 0.10),
        EstadoPotrero.baja => Colors.transparent,
      };
}

/// Marco redondeado para el mapa dentro de una pantalla.
class MarcoMapa extends StatelessWidget {
  const MarcoMapa({super.key, required this.child, this.alto = 300});

  final Widget child;
  final double alto;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AgroEspacio.radio),
      child: SizedBox(height: alto, child: child),
    );
  }
}
