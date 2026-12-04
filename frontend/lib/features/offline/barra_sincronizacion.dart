import 'package:flutter/material.dart';

import '../../core/offline.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';

/// Franja inferior, común a toda la app: sin conexión, registros por enviar y
/// rechazados. No ocupa espacio cuando todo está al día.
class BarraSincronizacion extends StatelessWidget {
  const BarraSincronizacion({super.key, required this.offline, required this.navegador});

  final Offline offline;
  final GlobalKey<NavigatorState> navegador;

  void _verCola() {
    final c = navegador.currentContext;
    if (c != null) mostrarCola(c, offline);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: offline,
      builder: (context, _) {
        final porEnviar = offline.porEnviar;
        final rechazados = offline.rechazados.length;
        if (!offline.sinConexion && offline.copiaDel == null && porEnviar == 0 && rechazados == 0) {
          return const SizedBox.shrink();
        }
        final esquema = Theme.of(context).colorScheme;
        final t = Theme.of(context).textTheme;

        final partes = <String>[
          if (offline.sinConexion) 'Sin conexión',
          if (offline.copiaDel != null) 'datos del ${_cuando(offline.copiaDel!)}',
          if (porEnviar > 0) '$porEnviar ${porEnviar == 1 ? 'registro' : 'registros'} por enviar',
          if (rechazados > 0) '$rechazados no ${rechazados == 1 ? 'aceptado' : 'aceptados'}',
        ];
        final alerta = rechazados > 0;
        final color = alerta ? esquema.error : esquema.onSurfaceVariant;

        return Material(
          color: alerta ? esquema.errorContainer : esquema.surfaceContainerHigh,
          child: SafeArea(
            top: false,
            child: InkWell(
              onTap: offline.cola.isEmpty ? null : _verCola,
              child: Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: AgroEspacio.s),
                  child: Row(
                    children: [
                      Icon(
                        alerta
                            ? Icons.error_outline
                            : offline.sinConexion
                                ? Icons.cloud_off_outlined
                                : Icons.cloud_upload_outlined,
                        size: 20,
                        color: color,
                      ),
                      const SizedBox(width: AgroEspacio.s),
                      Expanded(
                        child: Text(partes.join(' · '),
                            style: t.bodySmall?.copyWith(color: alerta ? esquema.onErrorContainer : null)),
                      ),
                      if (porEnviar > 0 && !offline.sinConexion)
                        TextButton(onPressed: offline.sincronizar, child: const Text('Enviar ahora'))
                      else if (offline.cola.isNotEmpty)
                        TextButton(onPressed: _verCola, child: const Text('Ver')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _cuando(DateTime d) {
    final hoy = DateTime.now();
    final hora = '${dosDigitos(d.hour)}:${dosDigitos(d.minute)}';
    final mismoDia = d.year == hoy.year && d.month == hoy.month && d.day == hoy.day;
    return mismoDia ? 'las $hora' : '${formatearFecha(d)} $hora';
  }
}

/// Aviso tras guardar algo en la cola.
void avisarEnCola(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
    content: Text('Sin conexión: quedó guardado en el teléfono y se enviará solo al volver la señal.'),
  ));
}

/// Lista de lo guardado en el teléfono. Lo rechazado se puede descartar.
Future<void> mostrarCola(BuildContext context, Offline offline) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) => ListenableBuilder(
      listenable: offline,
      builder: (context, _) {
        final t = Theme.of(context).textTheme;
        final esquema = Theme.of(context).colorScheme;
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
          children: [
            Text('Guardado en el teléfono', style: t.headlineSmall),
            const SizedBox(height: AgroEspacio.s),
            Text(
              'Lo registrado sin señal se envía solo cuando vuelve la conexión. '
              'Si el servidor no acepta algo, aparece aquí con el motivo.',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
            ),
            const SizedBox(height: AgroEspacio.m),
            if (offline.cola.isEmpty) Text('Todo enviado.', style: t.bodyMedium),
            for (final p in offline.cola)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(p.rechazado ? Icons.error_outline : Icons.schedule,
                    color: p.rechazado ? esquema.error : esquema.onSurfaceVariant),
                title: Text(p.descripcion),
                subtitle: Text(p.rechazado
                    ? p.error!
                    : 'Registrado ${formatearFecha(p.creadoEn)} ${dosDigitos(p.creadoEn.hour)}:${dosDigitos(p.creadoEn.minute)}'),
                trailing: p.rechazado
                    ? IconButton(
                        tooltip: 'Descartar',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => offline.descartar(p.id),
                      )
                    : null,
              ),
          ],
        );
      },
    ),
  );
}
