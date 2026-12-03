import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../produccion/animal_page.dart';
import '../produccion/modelos.dart';
import 'modelos.dart';
import 'panel_economia.dart';
import 'precios_sheet.dart';

/// Costo, valor y ganancia de cada animal de la finca (solo ADMIN/GERENTE).
class RentabilidadPage extends StatefulWidget {
  const RentabilidadPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<RentabilidadPage> createState() => _RentabilidadPageState();
}

class _RentabilidadPageState extends State<RentabilidadPage> {
  EconomiaHato? _hato;
  String? _error;

  ApiClient get _api => widget.sesion.api;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final j = await _api.get('/api/establecimientos/${widget.establecimiento.id}/economia') as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _hato = EconomiaHato.desdeJson(j);
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _precios() async {
    if (await mostrarPreciosKilo(context, api: _api)) _cargar();
  }

  Future<void> _abrir(String animalId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AnimalPage(sesion: widget.sesion, animalId: animalId, establecimiento: widget.establecimiento),
    ));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final h = _hato;
    final activos = h?.animales.where((a) => a.estado == EstadoAnimal.activo).toList() ?? const [];
    final cerrados = h?.animales.where((a) => a.estado != EstadoAnimal.activo).toList() ?? const [];
    final sinPrecioKilo = h != null && h.precios.every((p) => p.usdKg == null);

    return PantallaHierbas(
      titulo: 'Costo y ganancia',
      subtitulo: widget.establecimiento.nombre,
      acciones: [
        IconButton(tooltip: 'Precio del kilo en pie', icon: const Icon(Icons.sell_outlined), onPressed: _precios),
      ],
      cuerpo: _error != null
          ? Padding(
              padding: const EdgeInsets.all(AgroEspacio.l),
              child: PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudo calcular',
                texto: _error!,
                accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
              ),
            )
          : h == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (sinPrecioKilo) ...[
                                PanelEstado(
                                  icono: Icons.sell_outlined,
                                  titulo: 'Falta el precio del kilo',
                                  texto: 'Sin él no se puede estimar cuánto vale cada animal.',
                                  accion: FilledButton(
                                    style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
                                    onPressed: _precios,
                                    child: const Text('Fijar precios'),
                                  ),
                                ),
                                const SizedBox(height: AgroEspacio.m),
                              ],
                              _PanelTotales(
                                titulo: 'Hato actual',
                                totales: h.activos,
                                etiquetaValor: 'Vale hoy',
                                etiquetaGanancia: 'Ganancia posible',
                              ),
                              if (h.cerrados.animales > 0) ...[
                                const SizedBox(height: AgroEspacio.m),
                                _PanelTotales(
                                  titulo: 'Vendidos y muertos',
                                  totales: h.cerrados,
                                  etiquetaValor: 'Se vendió en',
                                  etiquetaGanancia: 'Ganancia real',
                                ),
                              ],
                              if (h.gastosSinRepartirUsd > 0) ...[
                                const SizedBox(height: AgroEspacio.s),
                                Text(
                                  '${usd(h.gastosSinRepartirUsd)} de gastos son de meses sin animales en la finca '
                                  'y no se repartieron.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                              const SizedBox(height: AgroEspacio.l),
                              if (activos.isNotEmpty) ...[
                                Text('Por animal · de mayor a menor ganancia (datos completos primero)',
                                    style: Theme.of(context).textTheme.titleMedium),
                                const SizedBox(height: AgroEspacio.s),
                                for (final a in activos) _FilaEconomia(a, alTocar: () => _abrir(a.animal.id)),
                              ],
                              if (cerrados.isNotEmpty) ...[
                                const SizedBox(height: AgroEspacio.m),
                                Text('Vendidos y muertos', style: Theme.of(context).textTheme.titleMedium),
                                const SizedBox(height: AgroEspacio.s),
                                for (final a in cerrados) _FilaEconomia(a, alTocar: () => _abrir(a.animal.id)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

class _PanelTotales extends StatelessWidget {
  const _PanelTotales({
    required this.titulo,
    required this.totales,
    required this.etiquetaValor,
    required this.etiquetaGanancia,
  });

  final String titulo;
  final Totales totales;
  final String etiquetaValor;
  final String etiquetaGanancia;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final g = totales.gananciaUsd;
    Widget cifra(String etiqueta, String valor, {Color? color}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta, style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
            Text(valor, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: color)),
          ],
        );
    return PanelVidrio(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$titulo · ${totales.animales} ${totales.animales == 1 ? 'animal' : 'animales'}', style: t.titleMedium),
          const SizedBox(height: AgroEspacio.m),
          Wrap(
            spacing: AgroEspacio.xl,
            runSpacing: AgroEspacio.m,
            children: [
              cifra('Costo', usd(totales.costoUsd)),
              cifra(etiquetaValor, usd(totales.valorUsd)),
              cifra(g >= 0 ? etiquetaGanancia : etiquetaGanancia.replaceFirst('Ganancia', 'Pérdida'), usdConSigno(g),
                  color: g >= 0 ? esquema.primary : esquema.error),
            ],
          ),
          if (totales.incompletos > 0) ...[
            const SizedBox(height: AgroEspacio.m),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline, size: 18, color: esquema.onSurfaceVariant),
              const SizedBox(width: AgroEspacio.s),
              Expanded(
                child: Text(
                  '${totales.incompletos} de ${totales.animales} con datos incompletos (sin precio de compra, '
                  'pesaje o precio del kilo): la ganancia real es menor. Están al final de la lista.',
                  style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _FilaEconomia extends StatelessWidget {
  const _FilaEconomia(this.e, {required this.alTocar});

  final EconomiaAnimal e;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final g = e.gananciaUsd;
    final detalle = [
      ?e.categoria,
      'costo ${formatearMonto(e.costoTotalUsd)}',
      if (e.valorUsd != null) '${e.origenValor == OrigenValor.venta ? 'venta' : 'vale'} ${formatearMonto(e.valorUsd!)}',
      if (e.estado != EstadoAnimal.activo) e.estado.etiqueta.toLowerCase(),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: AgroEspacio.s),
      child: FilaTranslucida(
        alTocar: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 12),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.animal.titulo, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text(detalle, style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: AgroEspacio.s),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(g == null ? 'Sin valor' : usdConSigno(g),
                    style: t.titleSmall?.copyWith(
                        color: g == null ? esquema.onSurfaceVariant : (g >= 0 ? esquema.primary : esquema.error))),
                if (e.avisos.isNotEmpty)
                  Text('Faltan datos', style: t.labelSmall?.copyWith(color: esquema.onSurfaceVariant)),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}
