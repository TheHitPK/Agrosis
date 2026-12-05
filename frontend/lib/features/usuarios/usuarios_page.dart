import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/sesion.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../establecimientos/establecimiento.dart';

class UsuarioCuenta {
  const UsuarioCuenta({
    required this.id,
    required this.nombre,
    required this.email,
    required this.rol,
    required this.activo,
    required this.debeCambiarClave,
    required this.establecimientoIds,
  });

  factory UsuarioCuenta.desdeJson(Map<String, dynamic> j) => UsuarioCuenta(
        id: j['id'] as String,
        nombre: j['nombre'] as String,
        email: j['email'] as String,
        rol: Rol.desde(j['rol'] as String),
        activo: j['activo'] as bool,
        debeCambiarClave: j['debeCambiarClave'] as bool? ?? false,
        establecimientoIds: [for (final e in j['establecimientoIds'] as List<dynamic>? ?? const []) e as String],
      );

  final String id;
  final String nombre;
  final String email;
  final Rol rol;
  final bool activo;
  final bool debeCambiarClave;
  final List<String> establecimientoIds;
}

/// Usuarios de la cuenta (solo el administrador).
class UsuariosPage extends StatefulWidget {
  const UsuariosPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<UsuariosPage> createState() => _UsuariosPageState();
}

class _Datos {
  const _Datos(this.usuarios, this.fincas);
  final List<UsuarioCuenta> usuarios;
  final List<Establecimiento> fincas;
}

class _UsuariosPageState extends State<UsuariosPage> {
  late Future<_Datos> _carga = _cargar();

  ApiClient get _api => widget.sesion.api;

  Future<_Datos> _cargar() async {
    final r = await Future.wait([_api.get('/api/usuarios'), _api.get('/api/establecimientos')]);
    return _Datos(
      [for (final u in r[0] as List<dynamic>) UsuarioCuenta.desdeJson(u as Map<String, dynamic>)],
      [for (final e in r[1] as List<dynamic>) Establecimiento.desdeJson(e as Map<String, dynamic>)],
    );
  }

  void _recargar() => setState(() {
        _carga = _cargar();
      });

  Future<void> _abrir(List<Establecimiento> fincas, [UsuarioCuenta? u]) async {
    final cambio = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => FormularioUsuario(api: _api, fincas: fincas, usuario: u),
    );
    if (cambio == true && mounted) _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Datos>(
      future: _carga,
      builder: (context, snap) {
        final datos = snap.data;
        return PantallaHierbas(
          titulo: 'Usuarios',
          subtitulo: widget.sesion.perfil!.clienteNombre,
          botonFlotante: datos == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _abrir(datos.fincas),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: const Text('Invitar usuario'),
                ),
          cuerpo: switch (snap) {
            AsyncSnapshot(hasError: true, :final error) => PanelEstado(
                icono: Icons.cloud_off_outlined,
                titulo: 'No se pudieron cargar los usuarios',
                texto: '$error',
                accion: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                  onPressed: _recargar,
                  child: const Text('Reintentar'),
                ),
              ),
            AsyncSnapshot(connectionState: ConnectionState.done) => _lista(datos!),
            _ => const Center(child: CircularProgressIndicator()),
          },
        );
      },
    );
  }

  Widget _lista(_Datos d) {
    final nombres = {for (final f in d.fincas) f.id: f.nombre};
    return RefreshIndicator(
      onRefresh: () async => _recargar(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.m, AgroEspacio.l, 96),
        children: [
          if (d.usuarios.length == 1)
            Padding(
              padding: const EdgeInsets.only(bottom: AgroEspacio.m),
              child: Text(
                'Por ahora solo estás tú. Invita a tu encargado, a los trabajadores o al veterinario: '
                'cada uno entra con su propio email y ve solo lo que le corresponde.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          for (final u in d.usuarios) ...[
            _FilaUsuario(
              u,
              fincas: [for (final id in u.establecimientoIds) nombres[id] ?? '—'],
              alTocar: u.rol == Rol.admin ? null : () => _abrir(d.fincas, u),
            ),
            const SizedBox(height: AgroEspacio.s),
          ],
        ],
      ),
    );
  }
}

class _FilaUsuario extends StatelessWidget {
  const _FilaUsuario(this.u, {required this.fincas, this.alTocar});

  final UsuarioCuenta u;
  final List<String> fincas;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    final alcance = u.rol.gestionaEstablecimientos ? 'Todas las fincas' : fincas.join(' · ');
    return Opacity(
      opacity: u.activo ? 1 : 0.6,
      child: FilaTranslucida(
        alTocar: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(AgroEspacio.m),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: esquema.primary.withValues(alpha: 0.12),
                foregroundColor: esquema.primary,
                child: Text(u.nombre.isEmpty ? '?' : u.nombre.characters.first.toUpperCase()),
              ),
              const SizedBox(width: AgroEspacio.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.nombre, style: t.titleSmall, overflow: TextOverflow.ellipsis),
                    Text(u.email,
                        style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant), overflow: TextOverflow.ellipsis),
                    const SizedBox(height: AgroEspacio.s),
                    Wrap(
                      spacing: AgroEspacio.s,
                      runSpacing: 4,
                      children: [
                        Etiqueta(u.rol.etiqueta),
                        if (!u.activo) Etiqueta('Desactivado', icono: Icons.block, color: esquema.error),
                        if (u.activo && u.debeCambiarClave)
                          Etiqueta('No ha entrado aún', icono: Icons.schedule, color: esquema.onSurfaceVariant),
                      ],
                    ),
                    if (u.rol != Rol.admin) ...[
                      const SizedBox(height: 4),
                      Text(alcance, style: t.bodySmall, overflow: TextOverflow.ellipsis, maxLines: 2),
                    ],
                  ],
                ),
              ),
              if (alTocar != null) Icon(Icons.chevron_right, color: esquema.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Alta (sin [usuario]) o edición. Devuelve true si cambió algo.
class FormularioUsuario extends StatefulWidget {
  const FormularioUsuario({super.key, required this.api, required this.fincas, this.usuario});

  final ApiClient api;
  final List<Establecimiento> fincas;
  final UsuarioCuenta? usuario;

  @override
  State<FormularioUsuario> createState() => _FormularioUsuarioState();
}

class _FormularioUsuarioState extends State<FormularioUsuario> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _email = TextEditingController();
  late Rol _rol = widget.usuario?.rol ?? Rol.operador;
  late bool _activo = widget.usuario?.activo ?? true;
  late final Set<String> _fincas = {
    ...?widget.usuario?.establecimientoIds,
    // Con una sola finca, el alta ya la deja marcada.
    if (widget.usuario == null && widget.fincas.length == 1) widget.fincas.first.id,
  };
  bool _enviando = false;
  String? _error;

  bool get _esNuevo => widget.usuario == null;
  bool get _necesitaFincas => !_rol.gestionaEstablecimientos;

  @override
  void dispose() {
    _nombre.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_necesitaFincas && _fincas.isEmpty) {
      setState(() => _error = 'Marca al menos una finca.');
      return;
    }
    setState(() => _enviando = true);
    final fincas = _necesitaFincas ? _fincas.toList() : <String>[];
    try {
      if (_esNuevo) {
        final r = await widget.api.post('/api/usuarios', {
          'nombre': _nombre.text.trim(),
          'email': _email.text.trim(),
          'rol': _rol.codigo,
          'establecimientoIds': fincas,
        }) as Map<String, dynamic>;
        if (!mounted) return;
        setState(() => _enviando = false);
        final u = UsuarioCuenta.desdeJson(r['usuario'] as Map<String, dynamic>);
        await mostrarClaveTemporal(context, u, r['claveTemporal'] as String);
      } else {
        await widget.api.put('/api/usuarios/${widget.usuario!.id}', {
          'rol': _rol.codigo,
          'activo': _activo,
          'establecimientoIds': fincas,
        });
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _nuevaClave() async {
    final u = widget.usuario!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Generar una clave temporal nueva?'),
        content: Text('${u.nombre} saldrá de la app en todos sus dispositivos y tendrá que entrar con la clave nueva.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Generar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('/api/usuarios/${u.id}/clave-temporal', {}) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _enviando = false);
      await mostrarClaveTemporal(context, u, r['claveTemporal'] as String);
      if (mounted) Navigator.of(context).pop(true);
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
    const separador = SizedBox(height: AgroEspacio.m);
    final u = widget.usuario;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, 0, AgroEspacio.l, AgroEspacio.l),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_esNuevo ? 'Invitar usuario' : u!.nombre, style: t.headlineSmall),
              if (!_esNuevo) Text(u!.email, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant)),
              const SizedBox(height: AgroEspacio.l),
              if (_esNuevo) ...[
                TextFormField(
                  controller: _nombre,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Nombre', hintText: 'José Pérez'),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  validator: (v) => (v?.trim().isEmpty ?? true) ? 'Campo requerido' : null,
                ),
                separador,
                TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(labelText: 'Email', helperText: 'Con este email entrará a la app'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: (v) {
                    final s = v?.trim() ?? '';
                    if (s.isEmpty) return 'Campo requerido';
                    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s) ? null : 'Email no válido';
                  },
                ),
                separador,
              ],
              DropdownButtonFormField<Rol>(
                initialValue: _rol,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Rol', helperText: _rol.descripcion, helperMaxLines: 2),
                items: [
                  for (final r in [Rol.gerente, Rol.operador, Rol.consulta])
                    DropdownMenuItem(value: r, child: Text(r.etiqueta)),
                ],
                onChanged: (r) => setState(() => _rol = r ?? _rol),
              ),
              if (_necesitaFincas) ...[
                const SizedBox(height: AgroEspacio.l),
                Text('Fincas que puede ver', style: t.titleSmall),
                const SizedBox(height: AgroEspacio.s),
                if (widget.fincas.isEmpty)
                  Text('Primero registra una finca.', style: t.bodyMedium)
                else
                  Wrap(
                    spacing: AgroEspacio.s,
                    runSpacing: AgroEspacio.s,
                    children: [
                      for (final f in widget.fincas)
                        FilterChip(
                          label: Text(f.nombre),
                          selected: _fincas.contains(f.id),
                          onSelected: (s) => setState(() => s ? _fincas.add(f.id) : _fincas.remove(f.id)),
                        ),
                    ],
                  ),
              ],
              if (!_esNuevo) ...[
                separador,
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Puede entrar a la app'),
                  subtitle: Text(_activo
                      ? 'Activo'
                      : 'Desactivado: sale de la app al momento. Lo que registró se conserva.'),
                  value: _activo,
                  onChanged: (v) => setState(() => _activo = v),
                ),
              ],
              if (_error != null) ...[separador, MensajeError(_error!)],
              const SizedBox(height: AgroEspacio.l),
              BotonPrincipal(
                texto: _esNuevo ? 'Invitar' : 'Guardar cambios',
                cargando: _enviando,
                alPresionar: _guardar,
              ),
              if (!_esNuevo && _activo) ...[
                const SizedBox(height: AgroEspacio.s),
                TextButton.icon(
                  onPressed: _enviando ? null : _nuevaClave,
                  icon: const Icon(Icons.key_outlined),
                  label: const Text('Olvidó su contraseña: generar una clave temporal'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// La clave temporal se ve una sola vez: el backend no la guarda en claro.
Future<void> mostrarClaveTemporal(BuildContext context, UsuarioCuenta u, String clave) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) {
      final t = Theme.of(c).textTheme;
      return AlertDialog(
        title: Text('Clave temporal de ${u.nombre}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Entrégale estos datos. Al entrar tendrá que elegir su propia contraseña.', style: t.bodyMedium),
            const SizedBox(height: AgroEspacio.m),
            Text('Email', style: t.labelMedium),
            SelectableText(u.email, style: t.bodyLarge),
            const SizedBox(height: AgroEspacio.s),
            Text('Clave temporal', style: t.labelMedium),
            SelectableText(clave, style: t.headlineSmall?.copyWith(fontFamily: 'monospace', letterSpacing: 2)),
            const SizedBox(height: AgroEspacio.m),
            Text('Anótala ahora: no se vuelve a mostrar.',
                style: t.bodySmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant)),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: 'Email: ${u.email}\nClave temporal: $clave'));
              if (c.mounted) {
                ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Copiado')));
              }
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copiar'),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Listo')),
        ],
      );
    },
  );
}
