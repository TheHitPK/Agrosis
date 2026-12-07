import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/fondo_hierbas.dart';
import '../../ui/marca.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../identificacion/qr_animal.dart';
import '../produccion/establecimiento_page.dart';
import '../usuarios/ajustes_cuenta_page.dart';
import '../usuarios/cambiar_clave_page.dart';
import '../usuarios/usuarios_page.dart';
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
    final datos = await widget.sesion.api.leer('/api/establecimientos') as List<dynamic>;
    return datos.map((e) => Establecimiento.desdeJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> _recargar() async {
    final f = _cargar();
    setState(() {
      _carga = f;
    });
    await f.catchError((_) => <Establecimiento>[]);
  }

  Future<void> _nuevo() async {
    final creado = await mostrarNuevoEstablecimiento(context, widget.sesion.api);
    if (creado != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('«${creado.nombre}» registrado')));
      _recargar();
    }
  }

  void _abrir(Establecimiento e) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EstablecimientoPage(sesion: widget.sesion, establecimiento: e),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final perfil = widget.sesion.perfil!;
    final t = Theme.of(context).textTheme;
    final puedeCrear = perfil.rol.gestionaEstablecimientos;

    return Scaffold(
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
                SliverToBoxAdapter(child: _Encabezado(
                  perfil: perfil,
                  alCerrar: widget.sesion.cerrar,
                  alAbrir: (pagina) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => pagina)),
                  sesion: widget.sesion,
                  alEscanear: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => EscanerQrPage(sesion: widget.sesion),
                  )),
                )),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, AgroEspacio.s),
                  sliver: SliverToBoxAdapter(child: Text('Establecimientos', style: t.headlineSmall)),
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
                      return _envolver(PanelEstado(
                        icono: Icons.cloud_off_outlined,
                        titulo: 'No se pudieron cargar los datos',
                        texto: snap.error is ApiException ? (snap.error as ApiException).mensaje : '${snap.error}',
                        accion: OutlinedButton(onPressed: _recargar, child: const Text('Reintentar')),
                      ));
                    }
                    final lista = snap.data!;
                    if (lista.isEmpty) {
                      return _envolver(PanelEstado(
                        icono: Icons.grass_outlined,
                        titulo: 'Aún no hay establecimientos',
                        texto: puedeCrear
                            ? 'Registra tu primera finca para empezar a cargar animales, potreros y eventos.'
                            : 'Pide a un administrador que te asigne un establecimiento.',
                        accion: puedeCrear
                            ? FilledButton.tonal(onPressed: _nuevo, child: const Text('Registrar el primero'))
                            : null,
                      ));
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
                        itemBuilder: (_, i) => _TarjetaEstablecimiento(lista[i], alTocar: () => _abrir(lista[i])),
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

  Widget _envolver(Widget hijo) =>
      SliverPadding(padding: const EdgeInsets.all(AgroEspacio.l), sliver: SliverToBoxAdapter(child: hijo));
}

enum _Cuenta { usuarios, ajustes, clave, salir }

class _Encabezado extends StatelessWidget {
  const _Encabezado({
    required this.perfil,
    required this.alCerrar,
    required this.alEscanear,
    required this.alAbrir,
    required this.sesion,
  });

  final Perfil perfil;
  final VoidCallback alCerrar;
  final VoidCallback alEscanear;
  final ValueChanged<Widget> alAbrir;
  final Sesion sesion;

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
          IconButton(tooltip: 'Escanear arete (QR)', icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: alEscanear),
          PopupMenuButton<_Cuenta>(
            tooltip: 'Cuenta',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (o) => switch (o) {
              _Cuenta.usuarios => alAbrir(UsuariosPage(sesion: sesion)),
              _Cuenta.ajustes => alAbrir(AjustesCuentaPage(sesion: sesion)),
              _Cuenta.clave => alAbrir(CambiarClavePage(sesion: sesion)),
              _Cuenta.salir => alCerrar(),
            },
            itemBuilder: (_) => [
              if (perfil.rol.administraUsuarios)
                const PopupMenuItem(
                  value: _Cuenta.usuarios,
                  child: ListTile(leading: Icon(Icons.group_outlined), title: Text('Usuarios')),
                ),
              if (perfil.rol.administraUsuarios)
                const PopupMenuItem(
                  value: _Cuenta.ajustes,
                  child: ListTile(leading: Icon(Icons.tune_rounded), title: Text('Ajustes de la cuenta')),
                ),
              const PopupMenuItem(
                value: _Cuenta.clave,
                child: ListTile(leading: Icon(Icons.key_outlined), title: Text('Cambiar contraseña')),
              ),
              const PopupMenuItem(
                value: _Cuenta.salir,
                child: ListTile(leading: Icon(Icons.logout_rounded), title: Text('Cerrar sesión')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TarjetaEstablecimiento extends StatelessWidget {
  const _TarjetaEstablecimiento(this.e, {required this.alTocar});

  final Establecimiento e;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label: 'Abrir ${e.nombre}',
      child: PanelVidrio(
        padding: const EdgeInsets.all(AgroEspacio.m + 4),
        onTap: alTocar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(e.nombre, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Icon(Icons.chevron_right_rounded, color: esquema.onSurfaceVariant),
              ],
            ),
            if (e.ubicacionTexto != null) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.place_outlined, size: 16, color: esquema.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(e.ubicacionTexto!,
                        style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ],
            const Spacer(),
            Wrap(
              spacing: AgroEspacio.s,
              runSpacing: AgroEspacio.xs,
              children: [
                if (e.superficieHa != null) Etiqueta(formatearHa(e.superficieHa!), icono: Icons.straighten_rounded),
                if (e.bioma != null) Etiqueta(e.bioma!.nombre, icono: Icons.terrain_outlined),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
