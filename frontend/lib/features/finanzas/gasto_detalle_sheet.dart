import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import 'factura.dart';
import 'modelos.dart';

/// Detalle de un gasto: ver o adjuntar la factura y anularlo.
/// Devuelve true si el gasto cambió (anulado o con factura nueva).
Future<bool?> mostrarDetalleGasto(BuildContext context, {required ApiClient api, required Gasto gasto}) async {
  var cambio = false;
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _DetalleGasto(api: api, gasto: gasto, alCambiar: () => cambio = true),
  );
  return cambio ? true : r;
}

class _DetalleGasto extends StatefulWidget {
  const _DetalleGasto({required this.api, required this.gasto, required this.alCambiar});

  final ApiClient api;
  final Gasto gasto;
  final VoidCallback alCambiar;

  @override
  State<_DetalleGasto> createState() => _DetalleGastoState();
}

class _DetalleGastoState extends State<_DetalleGasto> {
  late Gasto _gasto = widget.gasto;
  bool _enviando = false;
  String? _error;

  Future<void> _adjuntar() async {
    final f = await elegirFactura(context);
    if (f == null || !mounted) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final g = await subirFactura(widget.api, _gasto.id, f);
      widget.alCambiar();
      if (mounted) setState(() => _gasto = g);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _verFactura() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => FacturaPage(api: widget.api, gasto: _gasto)),
      );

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
      await widget.api.post('/api/finanzas/gastos/${_gasto.id}/anular', {'motivo': texto});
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
    final g = _gasto;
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
                          i.esIgtf && g.baseIgtf != null
                              ? 'Sobre $simbolo ${formatearMonto(g.baseIgtf!)} pagados en divisas'
                              : '${i.categoria.etiqueta} · ${formatearNumero(i.cantidad, decimales: 3)} × '
                                  '$simbolo ${formatearMonto(i.precioUnitario)}'
                                  '${i.alicuotaIva == 0 ? ' · exento' : ' + IVA ${formatearNumero(i.alicuotaIva)} %'}',
                          style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                        ),
                        if (i.destino != null) ...[
                          const SizedBox(height: AgroEspacio.xs),
                          Etiqueta(i.destinoNombre ?? i.destino!.etiqueta, icono: i.destino!.icono),
                        ],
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
          const SizedBox(height: AgroEspacio.l),
          if (g.facturaId != null)
            FilledButton.tonalIcon(
              onPressed: _verFactura,
              icon: Icon(g.facturaEsPdf ? Icons.picture_as_pdf_outlined : Icons.receipt_long_outlined),
              label: const Text('Ver factura'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
          if (!g.anulado) ...[
            if (g.facturaId != null) const SizedBox(height: AgroEspacio.s),
            OutlinedButton.icon(
              onPressed: _enviando ? null : _adjuntar,
              icon: _enviando
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.attach_file_rounded),
              label: Text(g.facturaId == null ? 'Adjuntar foto o PDF de la factura' : 'Cambiar la factura'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
          ],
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
