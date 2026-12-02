import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/fondo_hierbas.dart';
import '../../ui/marca.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import 'establecimiento.dart';
import 'nuevo_establecimiento_sheet.dart';

class InicioPage extends StatefulWidget {
  const InicioPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<InicioPage> createState() => _InicioPageState();
}

class _InicioPageState extends State<InicioPage> {
  late Future<List<Establecimiento>> _carga = _cargar();

  Future<List<Establecimiento>> _cargar() async {
    final datos = await widget.sesion.api.get('/api/establecimientos') as List<dynamic>;
    return datos.map((e) => Establecimiento.desdeJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> _recargar() async {
    final f = _cargar();
    setState(() => _carga = f);
    await f.catchError((_) => <Establecimiento>[]);
  }

  Future<void> _nuevo() async {
    final creado = await mostrarNuevoEstablecimiento(context, widget.sesion.api);
    if (creado != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('«${creado.nombre}» registrado')));
      _recargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final perfil = widget.sesion.perfil!;
    final t = Theme.of(context).textTheme;
    final puedeCrear = perfil.rol.gestionaEstablecimientos;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: puedeCrear
          ? FloatingActionButton.extended(
              onPressed: _nuevo,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo establecimiento'),
            )
          : null,
      body: FondoHierbas(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _recargar,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _Encabezado(perfil: perfil, alCerrar: widget.sesion.cerrar),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, AgroEspacio.s),
                  sliver: SliverToBoxAdapter(
                    child: Text('Establecimientos', style: t.headlineSmall),
                  ),
                ),
                FutureBuilder<List<Establecimiento>>(
                  future: _carga,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snap.hasError) {
                      final msg = snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}';
                      return _estado(
                        icono: Icons.cloud_off_outlined,
                        titulo: 'No se pudieron cargar los datos',
                        texto: msg,
                        accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                      );
                    }
                    final lista = snap.data!;
                    if (lista.isEmpty) {
                      return _estado(
                        icono: Icons.grass_outlined,
                        titulo: 'Aún no hay establecimientos',
                        texto: puedeCrear
                            ? 'Registra tu primera finca para empezar a cargar animales, potreros y eventos.'
                            : 'Pide a un administrador que te asigne un establecimiento.',
                        accion: puedeCrear
                            ? FilledButton.tonal(onPressed: _nuevo, child: const Text('Registrar el primero'))
                            : null,
                      );
                    }
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
                      sliver: SliverGrid.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 380,
                          mainAxisExtent: 150,
                          crossAxisSpacing: AgroEspacio.m,
                          mainAxisSpacing: AgroEspacio.m,
                        ),
                        itemCount: lista.length,
                        itemBuilder: (_, i) => _TarjetaEstablecimiento(lista[i]),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _estado({required IconData icono, required String titulo, required String texto, Widget? accion}) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return SliverPadding(
      padding: const EdgeInsets.all(AgroEspacio.l),
      sliver: SliverToBoxAdapter(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: PanelVidrio(
              padding: const EdgeInsets.all(AgroEspacio.xl),
              child: Column(
                children: [
                  Icon(icono, size: 40, color: esquema.primary),
                  const SizedBox(height: AgroEspacio.m),
                  Text(titulo, style: t.titleMedium, textAlign: TextAlign.center),
                  const SizedBox(height: AgroEspacio.s),
                  Text(texto,
                      style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant), textAlign: TextAlign.center),
                  if (accion != null) ...[const SizedBox(height: AgroEspacio.l), accion],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.perfil, required this.alCerrar});

  final Perfil perfil;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.s, 0),
      child: Row(
        children: [
          const Marca(tamano: 40, conNombre: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(perfil.clienteNombre, style: t.titleMedium, overflow: TextOverflow.ellipsis),
                Text('${perfil.nombre} · ${perfil.rol.etiqueta}',
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded),
            onPressed: alCerrar,
          ),
        ],
      ),
    );
  }
}

class _TarjetaEstablecimiento extends StatelessWidget {
  const _TarjetaEstablecimiento(this.e);

  final Establecimiento e;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final secundario = t.bodySmall?.copyWith(color: esquema.onSurfaceVariant);

    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m + 4),
      // TODO(fase 2): onTap -> detalle del establecimiento (animales, eventos).
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(e.nombre, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (e.ubicacionTexto != null) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                Icon(Icons.place_outlined, size: 16, color: esquema.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(child: Text(e.ubicacionTexto!, style: secundario, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ],
          const Spacer(),
          Wrap(
            spacing: AgroEspacio.s,
            runSpacing: AgroEspacio.xs,
            children: [
              if (e.superficieHa != null) _Etiqueta(Icons.straighten_rounded, formatearHa(e.superficieHa!)),
              if (e.bioma != null) _Etiqueta(Icons.terrain_outlined, e.bioma!.nombre),
            ],
          ),
        ],
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.icono, this.texto);

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: esquema.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 14, color: esquema.primary),
          const SizedBox(width: 6),
          Text(texto, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: esquema.primary)),
        ],
      ),
    );
  }
}
