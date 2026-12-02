import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/fondo_hierbas.dart';
import '../../ui/marca.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';

/// Inicio de sesión y alta de cuenta en una sola pantalla.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nombreCliente = TextEditingController();
  final _rif = TextEditingController();
  final _nombre = TextEditingController();

  bool _registro = false;
  bool _verClave = false;
  bool _enviando = false;
  String _tipo = 'PRODUCTOR';
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _password, _nombreCliente, _rif, _nombre]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _enviar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      if (_registro) {
        await widget.sesion.registrar(
          nombreCliente: _nombreCliente.text,
          rif: _rif.text,
          tipo: _tipo,
          nombre: _nombre.text,
          email: _email.text,
          password: _password.text,
        );
      } else {
        await widget.sesion.iniciar(_email.text, _password.text);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _alternarModo() => setState(() {
        _registro = !_registro;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      body: FondoHierbas(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.xl, AgroEspacio.l, 140),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(alignment: Alignment.centerLeft, child: Marca()),
                    const SizedBox(height: AgroEspacio.xl),
                    Text(_registro ? 'Crea tu cuenta' : 'Bienvenido', style: t.headlineSmall),
                    const SizedBox(height: AgroEspacio.xs),
                    Text(
                      _registro
                          ? 'Registra tu finca o empresa y empieza a gestionar tus establecimientos.'
                          : 'Gestión ganadera y agrícola de tus establecimientos.',
                      style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant),
                    ),
                    const SizedBox(height: AgroEspacio.l),
                    PanelVidrio(
                      child: AutofillGroup(
                        child: Form(
                          key: _form,
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_registro) ..._camposRegistro(),
                                TextFormField(
                                  controller: _email,
                                  decoration: const InputDecoration(labelText: 'Correo electrónico'),
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email],
                                  textInputAction: TextInputAction.next,
                                  validator: (v) {
                                    final s = v?.trim() ?? '';
                                    if (s.isEmpty) return 'Ingresa tu correo';
                                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) return 'Correo no válido';
                                    return null;
                                  },
                                ),
                                const SizedBox(height: AgroEspacio.m),
                                TextFormField(
                                  controller: _password,
                                  obscureText: !_verClave,
                                  decoration: InputDecoration(
                                    labelText: 'Contraseña',
                                    helperText: _registro ? 'Mínimo 8 caracteres' : null,
                                    suffixIcon: IconButton(
                                      tooltip: _verClave ? 'Ocultar contraseña' : 'Mostrar contraseña',
                                      icon: Icon(_verClave ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                                      onPressed: () => setState(() => _verClave = !_verClave),
                                    ),
                                  ),
                                  autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _enviando ? null : _enviar(),
                                  validator: (v) {
                                    if (v == null || v.isEmpty) return 'Ingresa tu contraseña';
                                    if (_registro && v.length < 8) return 'Debe tener al menos 8 caracteres';
                                    return null;
                                  },
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: AgroEspacio.m),
                                  _MensajeError(_error!),
                                ],
                                const SizedBox(height: AgroEspacio.l),
                                FilledButton(
                                  onPressed: _enviando ? null : _enviar,
                                  child: _enviando
                                      ? const SizedBox.square(
                                          dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                                      : Text(_registro ? 'Crear cuenta' : 'Entrar'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AgroEspacio.m),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_registro ? '¿Ya tienes cuenta?' : '¿Nuevo en Agrosis?',
                            style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
                        TextButton(
                          onPressed: _enviando ? null : _alternarModo,
                          child: Text(_registro ? 'Inicia sesión' : 'Crea una cuenta'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _camposRegistro() => [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'PRODUCTOR', label: Text('Productor'), icon: Icon(Icons.agriculture_outlined)),
            ButtonSegment(value: 'GESTOR', label: Text('Gestor'), icon: Icon(Icons.domain_outlined)),
          ],
          selected: {_tipo},
          onSelectionChanged: (s) => setState(() => _tipo = s.first),
          showSelectedIcon: false,
        ),
        const SizedBox(height: AgroEspacio.m),
        TextFormField(
          controller: _nombreCliente,
          decoration: InputDecoration(labelText: _tipo == 'PRODUCTOR' ? 'Nombre de la finca o empresa' : 'Nombre de la empresa gestora'),
          autofillHints: const [AutofillHints.organizationName],
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (v) => (v?.trim().isEmpty ?? true) ? 'Campo requerido' : null,
        ),
        const SizedBox(height: AgroEspacio.m),
        TextFormField(
          controller: _rif,
          decoration: const InputDecoration(labelText: 'RIF (opcional)', hintText: 'J-12345678-9'),
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          validator: (v) {
            final s = v?.trim() ?? '';
            if (s.isEmpty) return null;
            return RegExp(r'^[VEJPGvejpg]-?\d{8}-?\d$').hasMatch(s) ? null : 'Formato: J-12345678-9';
          },
        ),
        const SizedBox(height: AgroEspacio.m),
        TextFormField(
          controller: _nombre,
          decoration: const InputDecoration(labelText: 'Tu nombre'),
          autofillHints: const [AutofillHints.name],
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (v) => (v?.trim().isEmpty ?? true) ? 'Campo requerido' : null,
        ),
        const SizedBox(height: AgroEspacio.m),
      ];
}

class _MensajeError extends StatelessWidget {
  const _MensajeError(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: esquema.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
          border: Border.all(color: esquema.error.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 20, color: esquema.error),
            const SizedBox(width: AgroEspacio.s),
            Expanded(child: Text(texto, style: TextStyle(color: esquema.error))),
          ],
        ),
      ),
    );
  }
}
