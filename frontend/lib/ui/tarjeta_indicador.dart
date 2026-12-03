import 'package:flutter/material.dart';

import 'componentes.dart';
import 'tema.dart';

/// Indicador con su variación contra el periodo anterior.
/// La dirección se marca con icono + signo, no solo con color.
class TarjetaIndicador extends StatelessWidget {
  const TarjetaIndicador({
    super.key,
    required this.etiqueta,
    required this.valor,
    this.periodo,
    this.delta,
    this.deltaTexto,
    this.vs,
    this.nota,
    this.subirEsBueno = true,
  });

  final String etiqueta;
  final String valor;

  /// Periodo al que corresponde el valor ("Noviembre 2026").
  final String? periodo;
  final double? delta;
  final String? deltaTexto;
  final String? vs;
  final String? nota;

  /// False para indicadores donde subir es malo (gastos): invierte el color.
  final bool subirEsBueno;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final sube = (delta ?? 0) > 0;
    final igual = delta == null || delta == 0;
    final bueno = sube == subirEsBueno;
    final colorDelta = igual ? esquema.onSurfaceVariant : (bueno ? esquema.primary : esquema.error);
    final icono = igual ? Icons.trending_flat_rounded : (sube ? Icons.trending_up_rounded : Icons.trending_down_rounded);

    return FilaTranslucida(
      child: Padding(
        padding: const EdgeInsets.all(AgroEspacio.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(periodo == null ? etiqueta : '$etiqueta · $periodo',
                style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            const SizedBox(height: AgroEspacio.xs),
            Text(valor, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: AgroEspacio.xs),
            if (deltaTexto != null)
              Row(
                children: [
                  Icon(icono, size: 18, color: colorDelta, semanticLabel: sube ? 'sube' : (igual ? 'igual' : 'baja')),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: deltaTexto, style: TextStyle(color: colorDelta, fontWeight: FontWeight.w600)),
                        if (vs != null) TextSpan(text: ' $vs', style: TextStyle(color: esquema.onSurfaceVariant)),
                      ]),
                      style: t.bodySmall,
                    ),
                  ),
                ],
              )
            else if (nota != null)
              Text(nota!, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant))
            else if (vs != null)
              Text('Sin datos para comparar $vs', style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Fila de tarjetas: en pantallas angostas se apilan; en anchas van lado a lado.
class FilaTarjetas extends StatelessWidget {
  const FilaTarjetas({super.key, required this.tarjetas, this.anchoMinimo = 620});

  final List<Widget> tarjetas;
  final double anchoMinimo;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < anchoMinimo) {
        return Column(children: [
          for (final w in tarjetas) Padding(padding: const EdgeInsets.only(bottom: AgroEspacio.s), child: w),
        ]);
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tarjetas.length; i++) ...[
              if (i > 0) const SizedBox(width: AgroEspacio.s),
              Expanded(child: tarjetas[i]),
            ],
          ],
        ),
      );
    });
  }
}
