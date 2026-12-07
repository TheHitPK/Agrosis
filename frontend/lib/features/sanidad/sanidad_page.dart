import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../establecimientos/establecimiento.dart';
import '../produccion/animal_page.dart';
import '../produccion/modelos.dart';
import 'aplicacion_sheet.dart';
import 'guias.dart';
import 'modelos.dart';

/// Sanidad del establecimiento: agenda (dosis pendientes y retiros) y botiquín.
class SanidadPage extends StatefulWidget {
  const SanidadPage({super.key, required this.sesion, required this.establecimiento});

  final Sesion sesion;
  final Establecimiento establecimiento;

  @override
  State<SanidadPage> createState() => _SanidadPageState();
}

class _SanidadPageState extends State<SanidadPage> {
  Agenda? _agenda;
  List<Producto> _productos = const [];
  String? _error;

  ApiClient get _api => widget.sesion.api;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = await Future.wait([
        _api.leer('/api/establecimientos/${widget.establecimiento.id}/sanidad/agenda?dias=30'),
        _api.leer('/api/sanidad/productos'),
      ]);
      if (!mounted) return;
      setState(() {
        _agenda = Agenda.desdeJson(r[0] as Map<String, dynamic>);
        _productos = [for (final p in r[1] as List<dynamic>) Producto.desdeJson(p as Map<String, dynamic>)];
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  Future<void> _aplicacionMasiva() async {
    final r = await mostrarAplicacion(context, api: _api, establecimientoId: widget.establecimiento.id);
    if (r == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensajeAplicacion(r))));
    _cargar();
  }

  Future<void> _nuevoProducto() async {
    final p = await mostrarNuevoProducto(context, _api);
    if (p != null && mounted) _cargar();
  }

  void _abrirGuias() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => GuiasPage(sesion: widget.sesion, establecimiento: widget.establecimiento),
    ));
  }

  void _abrirAnimal(AnimalRef a) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => AnimalPage(sesion: widget.sesion, animalId: a.id, establecimiento: widget.establecimiento),
        ))
        .then((_) => _cargar());
  }

  @override
  Widget build(BuildContext context) {
    final puedeEscribir = widget.sesion.perfil!.rol.puedeEscribir;
    final a = _agenda;
    return PantallaHierbas(
      titulo: 'Sanidad',
      subtitulo: widget.establecimiento.nombre,
      botonFlotante: puedeEscribir
          ? FloatingActionButton.extended(
              onPressed: _aplicacionMasiva,
              icon: const Icon(Icons.vaccines_outlined),
              label: const Text('Aplicación masiva'),
            )
          : null,
      cuerpo: _error != null && a == null
          ? Padding(
              padding: const EdgeInsets.all(AgroEspacio.l),
              child: PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudo cargar la sanidad',
                texto: _error!,
                accion: OutlinedButton(onPressed: _cargar, child: const Text('Reintentar')),
              ),
            )
          : a == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, 112),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 820),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PanelVidrio(
                                padding: const EdgeInsets.symmetric(horizontal: AgroEspacio.s),
                                child: ListTile(
                                  leading: Icon(Icons.local_shipping_outlined,
                                      color: Theme.of(context).colorScheme.primary),
                                  title: const Text('Guías de movilización (SIGMAV)'),
                                  subtitle: const Text('Las guías del INSAI y las ventas que amparan'),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: _abrirGuias,
                                ),
                              ),
                              const SizedBox(height: AgroEspacio.m),
                              _seccionDosis(a),
                              const SizedBox(height: AgroEspacio.m),
                              _seccionRetiro(a),
                              const SizedBox(height: AgroEspacio.m),
                              _seccionBotiquin(puedeEscribir),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _titulo(String texto, String subtitulo, {Widget? accion}) {
    final t = Theme.of(context).textTheme;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(texto, style: t.titleMedium),
          Text(subtitulo, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
      ?accion,
    ]);
  }

  Widget _seccionDosis(Agenda a) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final vencidas = a.dosis.where((d) => d.vencida).length;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _titulo('Próximas dosis',
              vencidas > 0 ? '$vencidas vencidas · próximos 30 días' : 'Próximos 30 días'),
          const SizedBox(height: AgroEspacio.s),
          if (a.dosis.isEmpty)
            Text('No hay dosis pendientes. Al aplicar un producto puedes indicar la fecha de la próxima dosis.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant))
          else
            for (final d in a.dosis)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _abrirAnimal(d.animal),
                leading: Icon(d.tipo.icono, color: d.vencida ? esquema.error : esquema.primary),
                title: Text('${d.animal.titulo} · ${d.producto}'),
                subtitle: Text(d.tipo.etiqueta),
                trailing: Etiqueta(
                  d.vencida ? 'Vencida ${formatearFecha(d.fecha)}' : formatearFecha(d.fecha),
                  color: d.vencida ? esquema.error : null,
                ),
              ),
        ],
      ),
    );
  }

  Widget _seccionRetiro(Agenda a) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _titulo('En período de retiro', 'No vender para consumo ni enviar la leche hasta la fecha indicada'),
          const SizedBox(height: AgroEspacio.s),
          if (a.enRetiro.isEmpty)
            Text('Ningún animal en retiro.', style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant))
          else
            for (final r in a.enRetiro)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _abrirAnimal(r.animal),
                leading: Icon(Icons.timer_outlined, color: esquema.error),
                title: Text(r.animal.titulo),
                subtitle: Text([
                  if (r.carneHasta != null) 'Carne hasta ${formatearFecha(r.carneHasta!)}',
                  if (r.lecheHasta != null) 'Leche hasta ${formatearFecha(r.lecheHasta!)}',
                ].join(' · ')),
              ),
        ],
      ),
    );
  }

  Widget _seccionBotiquin(bool puedeEscribir) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return PanelVidrio(
      padding: const EdgeInsets.all(AgroEspacio.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _titulo(
            'Botiquín',
            'Productos con su retiro y costo: se copian a cada aplicación',
            accion: puedeEscribir
                ? TextButton.icon(onPressed: _nuevoProducto, icon: const Icon(Icons.add), label: const Text('Producto'))
                : null,
          ),
          const SizedBox(height: AgroEspacio.s),
          if (_productos.isEmpty)
            Text('Agrega tus vacunas, antiparasitarios y antibióticos con sus días de retiro.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant))
          else
            for (final p in _productos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(p.tipo.icono, color: esquema.primary),
                title: Text(p.nombre),
                subtitle: Text([
                  p.tipo.etiqueta,
                  if (p.principioActivo != null) p.principioActivo!,
                  'Retiro: ${p.retiroTexto}',
                ].join(' · ')),
                trailing: p.costoUnidadUsd == null
                    ? null
                    : Text('USD ${formatearMonto(p.costoUnidadUsd!)}/${p.unidad}', style: t.bodySmall),
              ),
        ],
      ),
    );
  }
}
