import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/fondo_hierbas.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';

/// Cambio de la clave propia. [obligatoria]: entró con una clave temporal y no
/// puede seguir sin elegir la suya (la pantalla reemplaza a toda la app).
class CambiarClavePage extends StatefulWidget {
  const CambiarClavePage({super.key, required this.sesion, this.obligatoria = false});

  final Sesion sesion;
  final bool obligatoria;

  @override
  State<CambiarClavePage> createState() => _CambiarClavePageState();
}

class _CambiarClavePageState extends State<CambiarClavePage> {
  final _form = GlobalKey<FormState>();
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _repetida = TextEditingController();
  bool _ver = false;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_actual, _nueva, _repetida]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      await widget.sesion.cambiarClave(_actual.text, _nueva.text);
      // Obligatoria: la sesión se renueva y la raíz pasa sola a la app.
      if (!widget.obligatoria && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contraseña cambiada. Se cerró la sesión en tus otros dispositivos.')),
        );
        Navigator.of(context).pop();
      }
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
    final perfil = widget.sesion.perfil!;
    const separador = SizedBox(height: AgroEspacio.m);

    final formulario = AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.obligatoria) ...[
              Text('Elige tu contraseña', style: t.headlineSmall),
              const SizedBox(height: AgroEspacio.s),
              Text(
                'Hola, ${perfil.nombre}. Entraste con una clave temporal de ${perfil.clienteNombre}. '
                'Antes de seguir, elige una contraseña que solo tú conozcas.',
                style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
              ),
              const SizedBox(height: AgroEspacio.l),
            ],
            TextFormField(
              controller: _actual,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: widget.obligatoria ? 'Clave temporal' : 'Contraseña actual',
                suffixIcon: IconButton(
                  tooltip: _ver ? 'Ocultar contraseñas' : 'Mostrar contraseñas',
                  icon: Icon(_ver ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _ver = !_ver),
                ),
              ),
              validator: (v) => (v == null || v.isEmpty) ? 'Campo requerido' : null,
            ),
            separador,
            TextFormField(
              controller: _nueva,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Contraseña nueva', helperText: 'Mínimo 8 caracteres'),
              validator: (v) {
                if (v == null || v.length < 8) return 'Mínimo 8 caracteres';
                if (v.length > 72) return 'Máximo 72 caracteres';
                if (v == _actual.text) return 'Debe ser distinta de la actual';
                return null;
              },
            ),
            separador,
            TextFormField(
              controller: _repetida,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Repite la contraseña nueva'),
              validator: (v) => v != _nueva.text ? 'No coincide' : null,
              onFieldSubmitted: (_) => _guardar(),
            ),
            if (_error != null) ...[separador, MensajeError(_error!)],
            const SizedBox(height: AgroEspacio.l),
            BotonPrincipal(texto: 'Guardar contraseña', cargando: _enviando, alPresionar: _guardar),
            if (widget.obligatoria) ...[
              const SizedBox(height: AgroEspacio.s),
              TextButton(onPressed: widget.sesion.cerrar, child: const Text('Salir')),
            ],
          ],
        ),
      ),
    );

    final cuerpo = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AgroEspacio.l),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: PanelVidrio(padding: const EdgeInsets.all(AgroEspacio.l), child: formulario),
        ),
      ),
    );

    if (widget.obligatoria) {
      return Scaffold(body: FondoHierbas(child: SafeArea(child: cuerpo)));
    }
    return PantallaHierbas(titulo: 'Cambiar contraseña', subtitulo: perfil.email, cuerpo: cuerpo);
  }
}
