import 'package:flutter/material.dart';

import '../../ui/tema.dart';

/// Qué se va a agregar: la especie y si se lleva uno por uno (con arete) o en grupo (lote).
typedef QueAgregar = ({int especieId, bool enGrupo});

/// Una sola puerta para agregar animales: pregunta la especie y, en los cerdos,
/// cómo los lleva la finca. Ganado, cabras y ovejas van siempre uno por uno; aves y patos, en grupo.
Future<QueAgregar?> elegirQueAgregar(BuildContext context) {
  return showModalBottomSheet<QueAgregar>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (_) => const _AgregarSheet(),
  );
}

class _Opcion {
  const _Opcion(this.especieId, this.nombre, this.icono, {this.enGrupo = false});
  final int especieId;
  final String nombre;
  final IconData icono;
  final bool enGrupo;
}

const _especies = [
  _Opcion(1, 'Ganado', Icons.pets_outlined),
  _Opcion(2, 'Cerdos', Icons.savings_outlined),
  _Opcion(3, 'Cabras', Icons.pets_outlined),
  _Opcion(4, 'Ovejas', Icons.pets_outlined),
  _Opcion(5, 'Gallinas', Icons.egg_outlined, enGrupo: true),
  _Opcion(6, 'Pollos de engorde', Icons.egg_alt_outlined, enGrupo: true),
  _Opcion(8, 'Patos ponedores', Icons.egg_outlined, enGrupo: true),
  _Opcion(7, 'Patos de engorde', Icons.egg_alt_outlined, enGrupo: true),
];

class _AgregarSheet extends StatefulWidget {
  const _AgregarSheet();

  @override
  State<_AgregarSheet> createState() => _AgregarSheetState();
}

class _AgregarSheetState extends State<_AgregarSheet> {
  /// Cerdos: falta elegir cómo se llevan.
  bool _cerdos = false;

  void _elegir(_Opcion o) {
    if (o.especieId == 2) {
      setState(() => _cerdos = true);
    } else {
      Navigator.of(context).pop((especieId: o.especieId, enGrupo: o.enGrupo));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _cerdos
            ? [
                Text('¿Cómo quieres llevar estos cerdos?', style: t.headlineSmall),
                const SizedBox(height: AgroEspacio.l),
                _Tarjeta(
                  icono: Icons.badge_outlined,
                  titulo: 'Uno por uno (con arete)',
                  texto: 'Cerdas y verracos de cría, o pocos cerdos. Cada uno tiene su ficha: servicios, partos, pesos.',
                  alTocar: () => Navigator.of(context).pop((especieId: 2, enGrupo: false)),
                ),
                const SizedBox(height: AgroEspacio.s),
                _Tarjeta(
                  icono: Icons.groups_outlined,
                  titulo: 'En grupo (lote)',
                  texto: 'Engorde, levante o lechones comprados. Se lleva el grupo: cantidad, muertes, alimento y venta.',
                  alTocar: () => Navigator.of(context).pop((especieId: 2, enGrupo: true)),
                ),
                const SizedBox(height: AgroEspacio.s),
                TextButton.icon(
                  onPressed: () => setState(() => _cerdos = false),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Otra especie'),
                ),
              ]
            : [
                Text('¿Qué vas a agregar?', style: t.headlineSmall),
                const SizedBox(height: AgroEspacio.l),
                for (final o in _especies) ...[
                  _Tarjeta(
                    icono: o.icono,
                    titulo: o.nombre,
                    texto: o.especieId == 2
                        ? 'Uno por uno o en grupo'
                        : o.enGrupo
                        ? 'En grupo (lote)'
                        : 'Uno por uno (con arete)',
                    alTocar: () => _elegir(o),
                  ),
                  const SizedBox(height: AgroEspacio.s),
                ],
              ],
      ),
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.icono, required this.titulo, required this.texto, required this.alTocar});

  final IconData icono;
  final String titulo;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        minVerticalPadding: 12,
        leading: Icon(icono, color: esquema.primary),
        title: Text(titulo),
        subtitle: Text(texto),
        trailing: const Icon(Icons.chevron_right),
        onTap: alTocar,
      ),
    );
  }
}
