import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import 'modelos.dart';

/// Rodeos, animales activos, lotes abiertos y activos en uso de una finca:
/// todo aquello a lo que se puede imputar una línea de gasto.
Future<List<OpcionDestino>> cargarDestinos(ApiClient api, String fincaId) async {
  final base = '/api/establecimientos/$fincaId';
  final r = await Future.wait([
    api.get('$base/rodeos'),
    api.get('$base/animales'),
    api.get('$base/lotes'),
    api.get('$base/activos'),
  ]);
  String animal(Map<String, dynamic> a) {
    final nombre = a['nombre'] as String?;
    return nombre == null ? a['identificacion'] as String : '${a['identificacion']} · $nombre';
  }

  return [
    for (final x in (r[0] as List<dynamic>).cast<Map<String, dynamic>>())
      if (x['activo'] != false) OpcionDestino(Destino.rodeo, x['id'] as String, x['nombre'] as String),
    for (final x in (r[3] as Map<String, dynamic>)['activos'] as List<dynamic>)
      if ((x as Map<String, dynamic>)['activo'] == true)
        OpcionDestino(Destino.activo, x['id'] as String, x['nombre'] as String),
    for (final x in (r[2] as List<dynamic>).cast<Map<String, dynamic>>())
      OpcionDestino(Destino.lote, x['id'] as String, x['codigo'] as String),
    for (final x in (r[1] as List<dynamic>).cast<Map<String, dynamic>>())
      OpcionDestino(Destino.animal, x['id'] as String, animal(x)),
  ];
}

/// Resultado de [elegirDestino]: `valor` null = toda la finca.
typedef DestinoElegido = ({OpcionDestino? valor});

/// Hoja para elegir a qué se imputa una línea: filtro por tipo y búsqueda.
Future<DestinoElegido?> elegirDestino(BuildContext context, List<OpcionDestino> opciones, OpcionDestino? actual) {
  return showModalBottomSheet<DestinoElegido>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _SelectorDestino(opciones: opciones, actual: actual),
  );
}

class _SelectorDestino extends StatefulWidget {
  const _SelectorDestino({required this.opciones, required this.actual});

  final List<OpcionDestino> opciones;
  final OpcionDestino? actual;

  @override
  State<_SelectorDestino> createState() => _SelectorDestinoState();
}

class _SelectorDestinoState extends State<_SelectorDestino> {
  late Destino? _tipo = widget.actual?.destino;
  String _busqueda = '';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final tipos = Destino.values.where((d) => widget.opciones.any((o) => o.destino == d)).toList();
    final q = _busqueda.trim().toLowerCase();
    final lista = widget.opciones
        .where((o) => (_tipo == null || o.destino == _tipo) && (q.isEmpty || o.nombre.toLowerCase().contains(q)))
        .toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.l),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Imputar a', style: t.headlineSmall),
                const SizedBox(height: AgroEspacio.xs),
                Text(
                  'Lo de un animal cuenta solo en su costo; lo de un rodeo se reparte entre sus animales; '
                  'lo de un lote o una máquina queda en su ficha.',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: AgroEspacio.m),
                Wrap(spacing: AgroEspacio.s, runSpacing: AgroEspacio.s, children: [
                  ChoiceChip(
                    label: const Text('Todo'),
                    selected: _tipo == null,
                    onSelected: (_) => setState(() => _tipo = null),
                  ),
                  for (final d in tipos)
                    ChoiceChip(
                      avatar: Icon(d.icono, size: 18),
                      label: Text(d.etiqueta),
                      selected: _tipo == d,
                      onSelected: (_) => setState(() => _tipo = d),
                    ),
                ]),
                const SizedBox(height: AgroEspacio.m),
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar por nombre o arete',
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _busqueda = v),
                ),
              ]),
            ),
            const SizedBox(height: AgroEspacio.s),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.home_work_outlined),
                    title: const Text('Toda la finca'),
                    subtitle: const Text('Se reparte entre todo el hato'),
                    selected: widget.actual == null,
                    onTap: () => Navigator.pop(context, (valor: null)),
                  ),
                  for (final o in lista)
                    ListTile(
                      leading: Icon(o.destino.icono),
                      title: Text(o.nombre),
                      subtitle: Text(o.destino.etiqueta),
                      selected: o == widget.actual,
                      onTap: () => Navigator.pop(context, (valor: o)),
                    ),
                  if (lista.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(AgroEspacio.l),
                      child: Text('Nada coincide con la búsqueda.', textAlign: TextAlign.center),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta "Gastos" en la ficha de un activo o un lote.
class TarjetaGastosImputados extends StatelessWidget {
  const TarjetaGastosImputados({super.key, required this.gastos, required this.nombre});

  final GastosImputados gastos;

  /// "esta máquina", "este lote"…
  final String nombre;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final g = gastos;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.receipt_long_outlined, color: esquema.primary),
            const SizedBox(width: AgroEspacio.s),
            Expanded(child: Text('Gastos', style: t.titleMedium)),
            Text('USD ${formatearMonto(g.totalUsd)}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: AgroEspacio.xs),
          Text(
            g.lineas == 0
                ? 'Todavía no hay gastos imputados a $nombre. Al cargar una factura, elige "Imputar a" en la línea.'
                : 'Últimos 12 meses: USD ${formatearMonto(g.ultimos12MesesUsd)} · '
                    '${g.lineas} ${g.lineas == 1 ? 'línea' : 'líneas'} de factura',
            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
          ),
          for (final l in g.recientes) ...[
            const Divider(height: AgroEspacio.l),
            Row(children: [
              Icon(l.categoria.icono, size: 20, color: esquema.onSurfaceVariant),
              const SizedBox(width: AgroEspacio.s),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.descripcion, style: t.bodyMedium),
                  Text(
                    [formatearFecha(l.fecha), ?l.proveedor].join(' · '),
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                  ),
                ]),
              ),
              Text('USD ${formatearMonto(l.montoUsd)}', style: t.bodyMedium),
            ]),
          ],
        ],
      ),
    );
  }
}
