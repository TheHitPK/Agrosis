import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

enum Rol {
  admin('ADMIN', 'Administrador'),
  gerente('GERENTE', 'Gerente'),
  operador('OPERADOR', 'Operador'),
  consulta('CONSULTA', 'Consulta');

  const Rol(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static Rol desde(String codigo) => Rol.values.firstWhere((r) => r.codigo == codigo);

  bool get gestionaEstablecimientos => this == Rol.admin || this == Rol.gerente;

  /// CONSULTA es solo lectura.
  bool get puedeEscribir => this != Rol.consulta;

  bool get administraUsuarios => this == Rol.admin;

  /// Qué puede hacer cada rol, en palabras del usuario.
  String get descripcion => switch (this) {
        Rol.admin => 'Dueño de la cuenta: todo, incluidos los usuarios.',
        Rol.gerente => 'Ve y maneja todas las fincas, y las finanzas.',
        Rol.operador => 'Registra animales y eventos solo en las fincas asignadas.',
        Rol.consulta => 'Solo mira las fincas asignadas; no puede cambiar nada.',
      };
}

class Perfil {
  const Perfil({
    required this.usuarioId,
    required this.nombre,
    required this.email,
    required this.rol,
    required this.clienteId,
    required this.clienteNombre,
    this.debeCambiarClave = false,
  });

  factory Perfil.desdeJson(Map<String, dynamic> j) {
    final u = j['usuario'] as Map<String, dynamic>;
    final c = j['cliente'] as Map<String, dynamic>;
    return Perfil(
      usuarioId: u['id'] as String,
      nombre: u['nombre'] as String,
      email: u['email'] as String,
      rol: Rol.desde(u['rol'] as String),
      clienteId: c['id'] as String,
      clienteNombre: c['nombre'] as String,
      debeCambiarClave: u['debeCambiarClave'] as bool? ?? false,
    );
  }

  final String usuarioId;
  final String nombre;
  final String email;
  final Rol rol;
  final String clienteId;
  final String clienteNombre;

  /// Entró con una clave temporal que le dio el administrador: debe elegir la suya.
  final bool debeCambiarClave;
}

enum EstadoSesion { iniciando, anonima, activa }

/// Estado de autenticación de la app. El token vive en almacenamiento seguro
/// (Keychain / Keystore / DPAPI; en web, localStorage cifrado).
class Sesion extends ChangeNotifier {
  Sesion(this.api, {FlutterSecureStorage? almacen}) : _almacen = almacen ?? const FlutterSecureStorage() {
    api.alExpirarSesion = cerrar;
  }

  static const _claveToken = 'agro.token';

  final ApiClient api;
  final FlutterSecureStorage _almacen;

  EstadoSesion estado = EstadoSesion.iniciando;
  Perfil? perfil;

  /// Recupera una sesión guardada y la valida contra el backend.
  Future<void> restaurar() async {
    final token = await _almacen.read(key: _claveToken);
    if (token == null) {
      _fijar(EstadoSesion.anonima, null);
      return;
    }
    api.token = token;
    try {
      final yo = await api.get('/api/auth/yo') as Map<String, dynamic>;
      _fijar(EstadoSesion.activa, Perfil.desdeJson(yo));
    } on ApiException catch (e) {
      // Sin conexión no se descarta el token: se reintenta en el próximo arranque.
      if (e.status != 0) await _almacen.delete(key: _claveToken);
      api.token = null;
      _fijar(EstadoSesion.anonima, null);
    }
  }

  Future<void> iniciar(String email, String password) async {
    final r = await api.post('/api/auth/login', {'email': email.trim(), 'password': password});
    await _guardar(r as Map<String, dynamic>);
  }

  Future<void> registrar({
    required String nombreCliente,
    required String? rif,
    required String tipo,
    required String nombre,
    required String email,
    required String password,
  }) async {
    final r = await api.post('/api/auth/registro', {
      'nombreCliente': nombreCliente.trim(),
      if (rif != null && rif.trim().isNotEmpty) 'rif': rif.trim(),
      'tipo': tipo,
      'nombre': nombre.trim(),
      'email': email.trim(),
      'password': password,
    });
    await _guardar(r as Map<String, dynamic>);
  }

  /// Cambia la clave propia. El backend cierra las demás sesiones y devuelve un token nuevo.
  Future<void> cambiarClave(String actual, String nueva) async {
    final r = await api.post('/api/auth/clave', {'actual': actual, 'nueva': nueva});
    await _guardar(r as Map<String, dynamic>);
  }

  Future<void> cerrar() async {
    api.token = null;
    await _almacen.delete(key: _claveToken);
    _fijar(EstadoSesion.anonima, null);
  }

  Future<void> _guardar(Map<String, dynamic> sesion) async {
    final token = sesion['token'] as String;
    api.token = token;
    await _almacen.write(key: _claveToken, value: token);
    _fijar(EstadoSesion.activa, Perfil.desdeJson(sesion));
  }

  void _fijar(EstadoSesion e, Perfil? p) {
    estado = e;
    perfil = p;
    notifyListeners();
  }
}
