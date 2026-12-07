import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../produccion/modelos.dart';
import 'modelos.dart';
import 'precios_sheet.dart';

String usd(double v) => '${formatearMonto(v)} USD';

/// "+145,00 USD" / "−80,00 USD": el signo va escrito, no solo en el color.
String usdConSigno(double v) => '${v >= 0 ? '+' : '−'}${formatearMonto(v.abs())} USD';

/// Costo y ganancia del animal (solo ADMIN/GERENTE). Se recarga cuando cambia la [clave]
/// (p. ej. tras un pesaje), porque el valor depende del peso.
class PanelEconomia extends StatefulWidget {
  const PanelEconomia({super.key, required this.api, required this.animal, required this.origen});

  final ApiClient api;
  final Animal animal;
  final Origen origen;

  @override
  State<PanelEconomia> createState() => _PanelEconomiaState();
}

class _PanelEconomiaState extends State<PanelEconomia> {
  EconomiaAnimal? _e;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final j = await widget.api.get('/api/animales/${widget.animal.id}/economia') as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _e = EconomiaAnimal.desdeJson(j);
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _costoInicial() async {
    final r = await mostrarCostoInicial(context,
        api: widget.api,
        animalId: widget.animal.id,
        esCompra: widget.origen == Origen.compra,
        actual: _e?.costoInicialUsd);
    if (r != null && mounted) setState(() => _e = r);
  }

  Future<void> _precios() async {
    if (await mostrarPreciosKilo(context, api: widget.api)) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final e = _e;

    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Text('Costo y ganancia', style: t.titleMedium)),
            IconButton(
              tooltip: 'Precio del kilo en pie',
              icon: const Icon(Icons.sell_outlined),
              onPressed: _precios,
            ),
          ]),
          if (_error != null)
            MensajeError(_error!)
          else if (e == null)
            const Padding(
              padding: EdgeInsets.all(AgroEspacio.m),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const SizedBox(height: AgroEspacio.s),
            _Resumen(e: e),
            const SizedBox(height: AgroEspacio.m),
            const Divider(height: 1),
            const SizedBox(height: AgroEspacio.s),
            _Linea(
              widget.origen == Origen.compra ? 'Precio de compra' : 'Valor de inventario',
              e.costoInicialUsd == null
                  ? (widget.origen == Origen.nacimiento ? 'Nació en la finca' : 'Sin cargar')
                  : usd(e.costoInicialUsd!),
              accion: widget.origen == Origen.nacimiento
                  ? null
                  : TextButton(
                      onPressed: _costoInicial,
                      child: Text(e.costoInicialUsd == null ? 'Cargar' : 'Cambiar'),
                    ),
            ),
            _Linea('Sanidad aplicada', usd(e.sanidadUsd)),
            _Linea('Gastos de la finca · ${e.diasEnFinca} días', usd(e.gastosFincaUsd)),
            for (final r in e.gastosPorCategoria) _Linea(r.etiqueta, usd(r.usd), sangria: true),
            if (e.costoDiaUsd != null) _Linea('Mantenerlo cuesta', '${usd(e.costoDiaUsd!)} por día'),
            if (e.origenValor == OrigenValor.estimado)
              _Linea('Valor estimado',
                  '${formatearNumero(e.pesoKg!)} kg × ${formatearMonto(e.precioKgUsd!)} USD/kg'),
            if (e.avisos.isNotEmpty) ...[
              const SizedBox(height: AgroEspacio.s),
              for (final a in e.avisos)
                Padding(
                  padding: const EdgeInsets.only(top: AgroEspacio.xs),
                  child: Row(children: [
                    Icon(Icons.info_outline, size: 18, color: esquema.onSurfaceVariant),
                    const SizedBox(width: AgroEspacio.s),
                    Expanded(child: Text(a, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant))),
                    if (a.contains('precio del kilo'))
                      TextButton(onPressed: _precios, child: const Text('Fijar precio')),
                  ]),
                ),
            ],
            const SizedBox(height: AgroEspacio.s),
            Text(
              'Los gastos de la finca (alimento, mano de obra…) se reparten entre los animales según los días '
              'que estuvieron cada mes. Las facturas de medicamentos no se reparten: cuentan al aplicarlos.',
              style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// Costo y resultado del lote (solo ADMIN/GERENTE). Viene dentro de la ficha del lote,
/// así que se actualiza con cada registro.
class PanelEconomiaLote extends StatelessWidget {
  const PanelEconomiaLote({super.key, required this.e, required this.cerrado});

  final EconomiaLote e;
  final bool cerrado;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final r = e.resultadoUsd;
    final etiquetaResultado = switch ((cerrado, (r ?? 0) >= 0)) {
      (true, true) => 'Ganancia',
      (true, false) => 'Pérdida',
      (false, true) => 'Ganancia posible',
      (false, false) => 'Pérdida posible',
    };
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Costo y resultado', style: t.titleMedium),
          const SizedBox(height: AgroEspacio.s),
          Wrap(
            spacing: AgroEspacio.xl,
            runSpacing: AgroEspacio.m,
            children: [
              _Cifra('Costo total', usd(e.costoTotalUsd)),
              _Cifra('Vendido', usd(e.ventasUsd + e.ventasHuevosUsd)),
              if (!cerrado) _Cifra('Vale en pie', e.valorEnPieUsd == null ? 'Sin datos' : usd(e.valorEnPieUsd!)),
              _Cifra(
                etiquetaResultado,
                r == null ? '—' : usdConSigno(r),
                color: r == null ? null : (r >= 0 ? esquema.primary : esquema.error),
              ),
            ],
          ),
          const SizedBox(height: AgroEspacio.m),
          const Divider(height: 1),
          const SizedBox(height: AgroEspacio.s),
          _Linea('Compra del lote', usd(e.compraUsd)),
          _Linea('Gastos imputados', usd(e.gastosUsd)),
          for (final g in e.gastosPorCategoria) _Linea(g.etiqueta, usd(g.usd), sangria: true),
          _Linea('Sanidad aplicada', usd(e.sanidadUsd)),
          if (e.costoPorAnimalUsd != null) _Linea('Costo por animal que entró', usd(e.costoPorAnimalUsd!)),
          if (e.costoKgUsd != null) _Linea('Costo por kg producido', '${formatearMonto(e.costoKgUsd!)} USD/kg'),
          if (e.precioKgUsd != null) _Linea('Precio del kilo vendido', '${formatearMonto(e.precioKgUsd!)} USD/kg'),
          if (e.ventasHuevosUsd > 0) ...[
            _Linea('Ventas de animales', usd(e.ventasUsd)),
            _Linea('Ventas de huevos', usd(e.ventasHuevosUsd)),
          ],
          if (e.costoPorHuevoUsd != null)
            _Linea('Costo por huevo', '${formatearNumero(e.costoPorHuevoUsd!, decimales: 3)} USD'),
          if (e.precioHuevoUsd != null)
            _Linea('Precio del huevo vendido', '${formatearNumero(e.precioHuevoUsd!, decimales: 3)} USD'),
          for (final a in e.avisos)
            Padding(
              padding: const EdgeInsets.only(top: AgroEspacio.xs),
              child: Row(children: [
                Icon(Icons.info_outline, size: 18, color: esquema.onSurfaceVariant),
                const SizedBox(width: AgroEspacio.s),
                Expanded(child: Text(a, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant))),
              ]),
            ),
          const SizedBox(height: AgroEspacio.s),
          Text(
            'Cuenta lo imputado al lote en finanzas y lo aplicado del botiquín. Lo que queda en pie se valora '
            'al precio del kilo de las ventas del propio lote.',
            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Resumen extends StatelessWidget {
  const _Resumen({required this.e});

  final EconomiaAnimal e;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final (etiquetaValor, etiquetaGanancia) = switch (e.origenValor) {
      OrigenValor.venta => ('Vendido en', e.gananciaUsd! >= 0 ? 'Ganancia' : 'Pérdida'),
      OrigenValor.muerte => ('Valor', 'Pérdida'),
      _ => ('Vale hoy', (e.gananciaUsd ?? 0) >= 0 ? 'Ganancia posible' : 'Pérdida posible'),
    };
    final ganancia = e.gananciaUsd;
    return Wrap(
      spacing: AgroEspacio.xl,
      runSpacing: AgroEspacio.m,
      children: [
        _Cifra('Costo total', usd(e.costoTotalUsd)),
        _Cifra(etiquetaValor, e.valorUsd == null ? 'Sin datos' : usd(e.valorUsd!)),
        _Cifra(
          etiquetaGanancia,
          ganancia == null ? '—' : usdConSigno(ganancia),
          color: ganancia == null ? null : (ganancia >= 0 ? esquema.primary : esquema.error),
        ),
      ],
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.etiqueta, this.valor, {this.color});

  final String etiqueta;
  final String valor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: t.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(valor, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }
}

class _Linea extends StatelessWidget {
  const _Linea(this.etiqueta, this.valor, {this.accion, this.sangria = false});

  final String etiqueta;
  final String valor;
  final Widget? accion;
  final bool sangria;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final suave = Theme.of(context).colorScheme.onSurfaceVariant;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: EdgeInsets.only(left: sangria ? AgroEspacio.m : 0),
        child: Row(children: [
          Expanded(
            child: Text(etiqueta, style: (sangria ? t.bodySmall : t.bodyMedium)?.copyWith(color: sangria ? suave : null)),
          ),
          Text(valor, style: sangria ? t.bodySmall?.copyWith(color: suave) : t.bodyMedium),
          ?accion,
        ]),
      ),
    );
  }
}
