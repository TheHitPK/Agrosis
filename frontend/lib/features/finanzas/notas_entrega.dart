/// Notas de entrega: documento NO fiscal, numerado, que respalda ventas ya
/// registradas (animales, lotes, huevos) mientras no haya máquina fiscal.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/api.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../establecimientos/establecimiento.dart';
import 'modelos.dart';
import 'nuevo_gasto_sheet.dart' show DialogoContacto;

// ============================================================================ modelos

class LineaNota {
  LineaNota.desdeJson(Map<String, dynamic> j)
      : linea = (j['linea'] as num).toInt(),
        descripcion = j['descripcion'] as String,
        cantidad = (j['cantidad'] as num).toInt(),
        pesoKg = (j['pesoKg'] as num?)?.toDouble(),
        montoUsd = (j['montoUsd'] as num).toDouble(),
        montoBs = (j['montoBs'] as num?)?.toDouble();

  final int linea;
  final String descripcion;
  final int cantidad;
  final double? pesoKg;
  final double montoUsd;
  final double? montoBs;
}

class NotaEntrega {
  NotaEntrega.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        numero = j['numero'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        anulada = j['estado'] == 'ANULADA',
        motivoAnulacion = j['motivoAnulacion'] as String?,
        establecimientoId = j['establecimientoId'] as String,
        finca = j['finca'] as String,
        fincaUbicacion = j['fincaUbicacion'] as String?,
        emisor = j['emisor'] as String,
        emisorRif = j['emisorRif'] as String?,
        receptor = j['receptor'] as String,
        receptorRif = j['receptorRif'] as String?,
        receptorTelefono = j['receptorTelefono'] as String?,
        receptorDireccion = j['receptorDireccion'] as String?,
        tasaBcv = (j['tasaBcv'] as num?)?.toDouble(),
        totalUsd = (j['totalUsd'] as num).toDouble(),
        totalBs = (j['totalBs'] as num?)?.toDouble(),
        observacion = j['observacion'] as String?,
        lineas = [for (final l in j['lineas'] as List<dynamic>) LineaNota.desdeJson(l as Map<String, dynamic>)];

  final String id;
  final String numero;
  final DateTime fecha;
  final bool anulada;
  final String? motivoAnulacion;
  final String establecimientoId;
  final String finca;
  final String? fincaUbicacion;
  final String emisor;
  final String? emisorRif;
  final String receptor;
  final String? receptorRif;
  final String? receptorTelefono;
  final String? receptorDireccion;
  final double? tasaBcv;
  final double totalUsd;
  final double? totalBs;
  final String? observacion;
  final List<LineaNota> lineas;
}

class NotaResumen {
  NotaResumen.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        numero = j['numero'] as String,
        fecha = DateTime.parse(j['fecha'] as String),
        anulada = j['estado'] == 'ANULADA',
        finca = j['finca'] as String,
        receptor = j['receptor'] as String,
        totalUsd = (j['totalUsd'] as num).toDouble(),
        lineas = (j['lineas'] as num).toInt();

  final String id;
  final String numero;
  final DateTime fecha;
  final bool anulada;
  final String finca;
  final String receptor;
  final double totalUsd;
  final int lineas;
}

/// Leyenda obligatoria: la nota no es una factura.
const leyendaNoFiscal = 'Documento no fiscal. No sustituye a la factura.';

// ============================================================================ nueva nota

/// Arma una nota con ventas de una finca que todavía no tienen nota. Devuelve
/// la nota emitida (o null).
class NuevaNotaPage extends StatefulWidget {
  const NuevaNotaPage({super.key, required this.api, required this.fincas, this.fincaId});

  final ApiClient api;
  final List<Establecimiento> fincas;
  final String? fincaId;

  @override
  State<NuevaNotaPage> createState() => _NuevaNotaPageState();
}

class _NuevaNotaPageState extends State<NuevaNotaPage> {
  final String _id = uuidV4();
  final _tasa = TextEditingController();
  final _direccion = TextEditingController();
  final _observacion = TextEditingController();
  late String? _fincaId = widget.fincaId ?? (widget.fincas.length == 1 ? widget.fincas.single.id : null);
  List<Venta>? _ventas;
  List<Contacto> _clientes = const [];
  Contacto? _cliente;
  final Set<String> _elegidas = {};
  DateTime _fecha = DateTime.now();
  bool _enviando = false;
  String? _error;
  String? _errorCarga;

  @override
  void initState() {
    super.initState();
    _cargarClientes();
    _cargarVentas();
  }

  @override
  void dispose() {
    for (final c in [_tasa, _direccion, _observacion]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarClientes() async {
    try {
      final r = await Future.wait([
        widget.api.get('/api/contactos?tipo=CLIENTE'),
        widget.api.get('/api/finanzas/tasa-reciente'),
      ]);
      if (!mounted) return;
      setState(() {
        _clientes = [for (final c in r[0] as List<dynamic>) Contacto.desdeJson(c as Map<String, dynamic>)];
        final tasa = (r[1] as Map<String, dynamic>)['tasaBcv'] as num?;
        if (tasa != null && _tasa.text.isEmpty) _tasa.text = formatearNumero(tasa, decimales: 2);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorCarga = e.mensaje);
    }
  }

  Future<void> _cargarVentas() async {
    final finca = _fincaId;
    setState(() {
      _ventas = null;
      _elegidas.clear();
    });
    if (finca == null) return;
    try {
      final r = await widget.api.get('/api/finanzas/ventas?establecimientoId=$finca') as List<dynamic>;
      if (!mounted || finca != _fincaId) return;
      setState(() {
        _errorCarga = null;
        _ventas = [for (final v in r) Venta.desdeJson(v as Map<String, dynamic>)];
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorCarga = e.mensaje);
    }
  }

  Future<void> _nuevoCliente() async {
    final c = await showDialog<Contacto>(
      context: context,
      builder: (_) => DialogoContacto(api: widget.api, cliente: true),
    );
    if (c != null && mounted) {
      setState(() {
        _clientes = [..._clientes, c]..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
        _cliente = c;
      });
    }
  }

  Future<void> _emitir() async {
    setState(() => _error = null);
    final tasaTexto = _tasa.text.trim();
    final tasa = tasaTexto.isEmpty ? null : leerNumero(tasaTexto);
    if (_fincaId == null) return setState(() => _error = 'Elige la finca');
    if (_cliente == null) return setState(() => _error = 'Elige a quién se le entrega');
    if (_elegidas.isEmpty) return setState(() => _error = 'Marca al menos una venta');
    if (tasaTexto.isNotEmpty && (tasa == null || tasa <= 0)) return setState(() => _error = 'Tasa BCV no válida');
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/api/finanzas/notas', {
        'id': _id,
        'establecimientoId': _fincaId,
        'contactoId': _cliente!.id,
        'fecha': fechaIso(_fecha),
        'tasaBcv': ?tasa,
        'eventoIds': [
          for (final v in _ventas!)
            if (_elegidas.contains(v.eventoId)) v.eventoId,
        ],
        if (_direccion.text.trim().isNotEmpty) 'direccion': _direccion.text.trim(),
        if (_observacion.text.trim().isNotEmpty) 'observacion': _observacion.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(NotaEntrega.desdeJson(r as Map<String, dynamic>));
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
    final ventas = _ventas;
    final pendientes = ventas?.where((v) => v.notaId == null && v.precioUsd != null).toList() ?? const <Venta>[];
    final sinPrecio = ventas?.where((v) => v.notaId == null && v.precioUsd == null).length ?? 0;
    final total = pendientes.where((v) => _elegidas.contains(v.eventoId)).fold<double>(0, (s, v) => s + v.precioUsd!);

    return PantallaHierbas(
      titulo: 'Nueva nota de entrega',
      cuerpo: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          Text('Respalda ventas ya registradas. $leyendaNoFiscal',
              style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
          sep,
          if (widget.fincas.length > 1)
            DropdownButtonFormField<String>(
              initialValue: _fincaId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Finca'),
              items: [for (final f in widget.fincas) DropdownMenuItem(value: f.id, child: Text(f.nombre))],
              onChanged: (v) {
                _fincaId = v;
                _cargarVentas();
              },
            ),
          if (widget.fincas.length > 1) sep,
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<Contacto>(
                initialValue: _cliente,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Entregado a'),
                items: [
                  for (final c in _clientes)
                    DropdownMenuItem(value: c, child: Text(c.titulo, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (c) => setState(() => _cliente = c),
              ),
            ),
            IconButton(
              tooltip: 'Nuevo cliente',
              onPressed: _nuevoCliente,
              icon: const Icon(Icons.person_add_alt_outlined),
            ),
          ]),
          sep,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: CampoFecha(etiqueta: 'Fecha', valor: _fecha, alCambiar: (f) => setState(() => _fecha = f!)),
            ),
            const SizedBox(width: AgroEspacio.m),
            Expanded(
              child: TextField(
                controller: _tasa,
                decoration: const InputDecoration(labelText: 'Tasa BCV (opcional)', suffixText: 'Bs/USD'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
          ]),
          sep,
          TextField(
            controller: _direccion,
            decoration: const InputDecoration(labelText: 'Dirección de entrega (opcional)'),
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: AgroEspacio.l),
          Text('Ventas sin nota', style: t.titleMedium),
          const SizedBox(height: AgroEspacio.s),
          if (_errorCarga != null)
            MensajeError(_errorCarga!)
          else if (_fincaId == null)
            Text('Elige la finca para ver sus ventas.', style: t.bodyMedium)
          else if (ventas == null)
            const Center(child: Padding(padding: EdgeInsets.all(AgroEspacio.l), child: CircularProgressIndicator()))
          else if (pendientes.isEmpty)
            const PanelEstado(
              icono: Icons.receipt_long_outlined,
              titulo: 'No hay ventas sin nota',
              texto: 'Registra la venta en la ficha del animal o del lote (con su precio) y vuelve aquí.',
            )
          else
            for (final v in pendientes)
              CheckboxListTile(
                value: _elegidas.contains(v.eventoId),
                onChanged: (s) => setState(() => s == true ? _elegidas.add(v.eventoId) : _elegidas.remove(v.eventoId)),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(tituloVenta(v)),
                subtitle: Text([
                  formatearFecha(v.fecha),
                  if (v.comprador != null) v.comprador!,
                  if (v.pesoKg != null) '${formatearNumero(v.pesoKg!)} kg',
                ].join(' · ')),
                secondary: Text('USD ${formatearMonto(v.precioUsd!)}', style: t.titleSmall),
              ),
          if (sinPrecio > 0) ...[
            const SizedBox(height: AgroEspacio.s),
            Text('$sinPrecio ${sinPrecio == 1 ? 'venta sin precio no aparece' : 'ventas sin precio no aparecen'}: '
                'la nota necesita el monto.',
                style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ],
          sep,
          TextField(
            controller: _observacion,
            decoration: const InputDecoration(labelText: 'Observación (opcional)'),
            textCapitalization: TextCapitalization.sentences,
            maxLines: 2,
          ),
          sep,
          Text('${_elegidas.length} ${_elegidas.length == 1 ? 'venta' : 'ventas'} · USD ${formatearMonto(total)}',
              style: t.titleMedium),
          if (_error != null) ...[sep, MensajeError(_error!)],
          const SizedBox(height: AgroEspacio.l),
          BotonPrincipal(texto: 'Emitir nota', cargando: _enviando, alPresionar: _emitir),
        ],
      ),
    );
  }
}

/// "T-1 · Lucero", "Lote C-1 · 5 cabezas", "Lote P-2 · 300 huevos".
String tituloVenta(Venta v) => switch (v.tipo) {
      TipoVenta.animal => v.nombreAnimal == null ? v.identificacion : '${v.identificacion} · ${v.nombreAnimal}',
      TipoVenta.lote => 'Lote ${v.identificacion} · ${formatearNumero(v.cantidad, decimales: 0)} cabezas',
      TipoVenta.huevos => 'Lote ${v.identificacion} · ${formatearNumero(v.cantidad, decimales: 0)} huevos',
    };

/// "2026-12-07".
String fechaIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ============================================================================ ficha

/// La nota: lo que dice el papel, imprimir/compartir el PDF y anular.
/// Devuelve true si se anuló.
class NotaEntregaPage extends StatefulWidget {
  const NotaEntregaPage({super.key, required this.api, required this.nota});

  final ApiClient api;
  final NotaEntrega nota;

  @override
  State<NotaEntregaPage> createState() => _NotaEntregaPageState();
}

class _NotaEntregaPageState extends State<NotaEntregaPage> {
  late NotaEntrega _nota = widget.nota;
  bool _cambio = false;
  String? _error;

  Future<void> _imprimir() => Printing.layoutPdf(
        name: 'Nota de entrega ${_nota.numero}',
        onLayout: (_) => generarPdfNota(_nota),
      );

  Future<void> _compartir() async =>
      Printing.sharePdf(bytes: await generarPdfNota(_nota), filename: 'nota-${_nota.numero}.pdf');

  Future<void> _anular() async {
    final motivo = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Anular la nota ${_nota.numero}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('El número no se reutiliza y sus ventas quedan libres para otra nota.'),
          const SizedBox(height: AgroEspacio.m),
          TextField(
            controller: motivo,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Motivo'),
            textCapitalization: TextCapitalization.sentences,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular')),
        ],
      ),
    );
    final texto = motivo.text.trim();
    motivo.dispose();
    if (ok != true || !mounted) return;
    if (texto.isEmpty) return setState(() => _error = 'Escribe el motivo de la anulación');
    try {
      final r = await widget.api.post('/api/finanzas/notas/${_nota.id}/anular', {'motivo': texto});
      if (mounted) {
        setState(() {
          _nota = NotaEntrega.desdeJson(r as Map<String, dynamic>);
          _cambio = true;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final n = _nota;
    final suave = t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant);
    const sep = SizedBox(height: AgroEspacio.m);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) Navigator.of(context).pop(_cambio);
      },
      child: PantallaHierbas(
        titulo: 'Nota ${n.numero}',
        acciones: [
          IconButton(tooltip: 'Imprimir', onPressed: _imprimir, icon: const Icon(Icons.print_outlined)),
          IconButton(tooltip: 'Compartir PDF', onPressed: _compartir, icon: const Icon(Icons.share_outlined)),
          if (!n.anulada)
            IconButton(tooltip: 'Anular la nota', onPressed: _anular, icon: const Icon(Icons.block_outlined)),
        ],
        cuerpo: ListView(
          padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
          children: [
            if (n.anulada) ...[
              MensajeError('Anulada: ${n.motivoAnulacion ?? ''}'),
              sep,
            ],
            Text('${formatearFecha(n.fecha)} · ${n.finca}', style: suave),
            sep,
            Text('Entregado a', style: t.labelLarge),
            Text(n.receptor, style: t.titleMedium),
            if (n.receptorRif != null) Text('RIF ${n.receptorRif}', style: suave),
            if (n.receptorTelefono != null) Text(n.receptorTelefono!, style: suave),
            if (n.receptorDireccion != null) Text(n.receptorDireccion!, style: suave),
            const SizedBox(height: AgroEspacio.l),
            for (final l in n.lineas)
              Padding(
                padding: const EdgeInsets.only(bottom: AgroEspacio.s),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(l.descripcion, style: t.bodyLarge)),
                  const SizedBox(width: AgroEspacio.m),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('USD ${formatearMonto(l.montoUsd)}', style: t.titleSmall),
                    if (l.montoBs != null) Text('Bs ${formatearMonto(l.montoBs!)}', style: t.bodySmall),
                  ]),
                ]),
              ),
            const Divider(),
            Row(children: [
              Expanded(child: Text('Total', style: t.titleMedium)),
              Text('USD ${formatearMonto(n.totalUsd)}', style: t.titleMedium),
            ]),
            if (n.totalBs != null)
              Align(
                alignment: Alignment.centerRight,
                child: Text('Bs ${formatearMonto(n.totalBs!)} · tasa ${formatearNumero(n.tasaBcv!, decimales: 2)}',
                    style: suave),
              ),
            if (n.observacion != null) ...[sep, Text(n.observacion!, style: t.bodyMedium)],
            sep,
            Text(leyendaNoFiscal, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
            if (_error != null) ...[sep, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            FilledButton.icon(
              onPressed: _imprimir,
              icon: const Icon(Icons.print_outlined),
              label: const Text('Imprimir o guardar PDF'),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================ PDF

/// Hoja carta (una o más páginas) con el detalle, los totales y las firmas de entrega y recibido.
Future<Uint8List> generarPdfNota(NotaEntrega n) async {
  final tema = pw.ThemeData.withFont(
    base: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Regular.ttf')),
    bold: pw.Font.ttf(await rootBundle.load('assets/fuentes/Roboto-Bold.ttf')),
  );
  final doc = pw.Document(title: 'Nota de entrega ${n.numero}', author: n.emisor, theme: tema);
  final conBs = n.tasaBcv != null;
  const gris = PdfColors.grey700;
  final pequeno = pw.TextStyle(fontSize: 9, color: gris);

  pw.Widget celda(String texto, {bool derecha = false, bool negrita = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Text(texto,
            textAlign: derecha ? pw.TextAlign.right : pw.TextAlign.left,
            style: pw.TextStyle(fontSize: 10, fontWeight: negrita ? pw.FontWeight.bold : null)),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.all(18 * PdfPageFormat.mm),
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(leyendaNoFiscal, style: pequeno),
      pw.Text('${n.numero} · página ${ctx.pageNumber} de ${ctx.pagesCount}', style: pequeno),
    ]),
    build: (_) => [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(n.emisor, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            if (n.emisorRif != null) pw.Text('RIF ${n.emisorRif}', style: const pw.TextStyle(fontSize: 10)),
            pw.Text('Finca ${n.finca}${n.fincaUbicacion == null ? '' : ' · ${n.fincaUbicacion}'}',
                style: const pw.TextStyle(fontSize: 10)),
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('NOTA DE ENTREGA', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.Text('N° ${n.numero}', style: const pw.TextStyle(fontSize: 11)),
          pw.Text('Fecha: ${formatearFecha(n.fecha)}', style: const pw.TextStyle(fontSize: 10)),
        ]),
      ]),
      if (n.anulada) ...[
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.red800, width: 1.5)),
          child: pw.Text('ANULADA: ${n.motivoAnulacion ?? ''}',
              style: pw.TextStyle(color: PdfColors.red800, fontWeight: pw.FontWeight.bold)),
        ),
      ],
      pw.SizedBox(height: 14),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500, width: 0.6)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('Entregado a', style: pequeno),
          pw.Text(n.receptor, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.Text(
              [
                if (n.receptorRif != null) 'RIF ${n.receptorRif}',
                if (n.receptorTelefono != null) 'Tel. ${n.receptorTelefono}',
              ].join(' · '),
              style: const pw.TextStyle(fontSize: 10)),
          if (n.receptorDireccion != null) pw.Text(n.receptorDireccion!, style: const pw.TextStyle(fontSize: 10)),
        ]),
      ),
      pw.SizedBox(height: 14),
      pw.Table(
        border: pw.TableBorder(
          horizontalInside: const pw.BorderSide(color: PdfColors.grey400, width: 0.4),
          bottom: const pw.BorderSide(color: PdfColors.grey600, width: 0.6),
          top: const pw.BorderSide(color: PdfColors.grey600, width: 0.6),
        ),
        columnWidths: {
          0: const pw.FixedColumnWidth(24),
          1: const pw.FlexColumnWidth(),
          2: const pw.FixedColumnWidth(48),
          3: const pw.FixedColumnWidth(78),
          if (conBs) 4: const pw.FixedColumnWidth(92),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [
              celda('#', negrita: true),
              celda('Descripción', negrita: true),
              celda('Cant.', derecha: true, negrita: true),
              celda('USD', derecha: true, negrita: true),
              if (conBs) celda('Bs', derecha: true, negrita: true),
            ],
          ),
          for (final l in n.lineas)
            pw.TableRow(children: [
              celda('${l.linea}'),
              celda(l.descripcion),
              celda(formatearNumero(l.cantidad, decimales: 0), derecha: true),
              celda(formatearMonto(l.montoUsd), derecha: true),
              if (conBs) celda(l.montoBs == null ? '' : formatearMonto(l.montoBs!), derecha: true),
            ]),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Total USD ${formatearMonto(n.totalUsd)}',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          if (conBs) ...[
            pw.Text('Total Bs ${formatearMonto(n.totalBs!)}',
                style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.Text('Tasa BCV ${formatearNumero(n.tasaBcv!, decimales: 2)} Bs/USD', style: pequeno),
          ],
        ]),
      ),
      if (n.observacion != null) ...[
        pw.SizedBox(height: 12),
        pw.Text('Observación: ${n.observacion}', style: const pw.TextStyle(fontSize: 10)),
      ],
      pw.SizedBox(height: 56),
      pw.Row(children: [
        for (final rotulo in ['Entregado por', 'Recibido conforme'])
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 16),
              child: pw.Column(children: [
                pw.Divider(color: PdfColors.grey700, thickness: 0.6),
                pw.Text(rotulo, style: const pw.TextStyle(fontSize: 10)),
                pw.Text('Nombre, C.I. y firma', style: pequeno),
              ]),
            ),
          ),
      ]),
    ],
  ));
  return doc.save();
}
