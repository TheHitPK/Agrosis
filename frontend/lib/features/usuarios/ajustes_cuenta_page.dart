import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';

/// Ajustes de la cuenta: solo el ADMIN. Hoy, si las ventas exigen la guía SIGMAV.
class AjustesCuentaPage extends StatefulWidget {
  const AjustesCuentaPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<AjustesCuentaPage> createState() => _AjustesCuentaPageState();
}

class _AjustesCuentaPageState extends State<AjustesCuentaPage> {
  bool _guardando = false;
  String? _error;

  Future<void> _cambiar(bool exigir) async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.sesion.cambiarAjustes(exigirGuiaVenta: exigir);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exigir = widget.sesion.perfil?.exigirGuiaVenta ?? false;
    return PantallaHierbas(
      titulo: 'Ajustes de la cuenta',
      subtitulo: widget.sesion.perfil?.clienteNombre,
      cuerpo: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          PanelVidrio(
            padding: const EdgeInsets.symmetric(vertical: AgroEspacio.s),
            child: SwitchListTile(
              value: exigir,
              onChanged: _guardando ? null : _cambiar,
              title: const Text('Exigir guía en las ventas'),
              subtitle: const Text(
                'Toda venta de animales o de un lote necesita la guía de movilización SIGMAV del INSAI: '
                'la registrada o al menos su número. La venta de huevos no la pide.',
              ),
            ),
          ),
          if (_error != null) ...[const SizedBox(height: AgroEspacio.m), MensajeError(_error!)],
        ],
      ),
    );
  }
}
