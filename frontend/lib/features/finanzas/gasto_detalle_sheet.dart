import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'modelos.dart';

/// Detalle de un gasto con la opción de anularlo. Devuelve true si se anuló.
Future<bool?> mostrarDetalleGasto(BuildContext context, {required ApiClient api, required Gasto gasto}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _DetalleGasto(api: api, gasto: gasto),
  );
}

class _DetalleGasto extends StatefulWidget {
  const _DetalleGasto({required this.api, required this.gasto});

  final ApiClient api;
  final Gasto gasto;

  @override
  State<_DetalleGasto> createState() => _DetalleGastoState();
}

class _DetalleGastoState extends State<_DetalleGasto> {
  bool _enviando = false;
  String? _error;

  Future<void> _anular() async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Anular este gasto?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Queda en el historial marcado como anulado y deja de contar en los totales. '
                'Si había un error, después puedes cargarlo de nuevo.'),
            const SizedBox(height: AgroEspacio.m),
            TextField(
              controller: motivo,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Motivo', hintText: 'Monto mal cargado'),
            ),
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
    if (texto.isEmpty) {
      setState(() => _error = 'Indica el motivo de la anulación');
      return;
    }
    setState(() => _enviando = true);
    try {
      await widget.api.post('/api/finanzas/gastos/${widget.gasto.id}/anular', {'motivo': texto});
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = e.mensaje;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.gasto;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final simbolo = g.moneda.simbolo;
    Widget dato(String etiqueta, String valor) => Padding(
          padding: const EdgeInsets.only(bottom: AgroEspacio.xs),
          child: Row(children: [
            SizedBox(
              width: 120,
              child: Text(etiqueta, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
            ),
            Expanded(child: Text(valor, style: t.bodyMedium)),
          ]),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Text(g.titulo, style: t.headlineSmall)),
            if (g.anulado) Etiqueta('Anulado', color: esquema.error),
          ]),
          const SizedBox(height: AgroEspacio.m),
          dato('Fecha', formatearFecha(g.fecha)),
          dato('Imputado a', g.establecimientoNombre ?? 'General de la empresa'),
          if (g.proveedor != null) dato('Proveedor', g.proveedor!.titulo),
          if (g.numeroDocumento != null) dato('N° factura', g.numeroDocumento!),
          if (g.numeroControl != null) dato('N° control', g.numeroControl!),
          if (g.tasaBcv != null) dato('Tasa BCV', '${formatearNumero(g.tasaBcv!, decimales: 4)} Bs/USD'),
          if (g.observacion != null) dato('Observación', g.observacion!),
          if (g.anulado && g.motivoAnulacion != null) dato('Motivo anulación', g.motivoAnulacion!),
          const SizedBox(height: AgroEspacio.m),
          for (final i in g.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AgroEspacio.s),
              child: FilaTranslucida(
                child: Padding(
                  padding: const EdgeInsets.all(AgroEspacio.m),
                  child: Row(children: [
                    Icon(i.categoria.icono, color: esquema.primary),
                    const SizedBox(width: AgroEspacio.m),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.descripcion, style: t.titleSmall),
                        Text(
                          '${i.categoria.etiqueta} · ${formatearNumero(i.cantidad, decimales: 3)} × '
                          '$simbolo ${formatearMonto(i.precioUnitario)}'
                          '${i.alicuotaIva == 0 ? ' · exento' : ' + IVA ${formatearNumero(i.alicuotaIva)} %'}',
                          style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                        ),
                      ]),
                    ),
                    Text('$simbolo ${formatearMonto(i.monto)}', style: t.titleSmall),
                  ]),
                ),
              ),
            ),
          const Divider(height: AgroEspacio.l),
          Row(children: [
            Text('Total', style: t.titleMedium),
            const Spacer(),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('$simbolo ${formatearMonto(g.total)}', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              if (g.moneda == Moneda.ves)
                Text('USD ${formatearMonto(g.totalUsd)}', style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            ]),
          ]),
          if (_error != null) ...[const SizedBox(height: AgroEspacio.m), MensajeError(_error!)],
          if (!g.anulado) ...[
            const SizedBox(height: AgroEspacio.l),
            OutlinedButton.icon(
              onPressed: _enviando ? null : _anular,
              icon: const Icon(Icons.block_outlined),
              label: const Text('Anular gasto'),
              style: OutlinedButton.styleFrom(
                foregroundColor: esquema.error,
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
