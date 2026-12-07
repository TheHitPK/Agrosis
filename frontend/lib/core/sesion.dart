import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'almacen_drift.dart';
import 'api.dart';
import 'offline.dart';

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
    this.exigirGuiaVenta = false,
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
      exigirGuiaVenta: c['exigirGuiaVenta'] as bool? ?? false,
    );
  }

  /// Ajuste de la cuenta: toda venta de animales o de un lote lleva la guía SIGMAV.
  final bool exigirGuiaVenta;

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
  Sesion(this.api, {FlutterSecureStorage? almacen, AlmacenLocal? local})
      : _almacen = almacen ?? const FlutterSecureStorage() {
    offline = Offline(api, local ?? almacenPorDefecto());
    api.alExpirarSesion = cerrar;
  }

  static const _claveToken = 'agro.token';
  /// Perfil de la última sesión: permite abrir la app en el campo sin señal.
  static const _clavePerfil = 'agro.perfil';

  final ApiClient api;
  final FlutterSecureStorage _almacen;

  /// Copia local y cola de lo registrado sin señal.
  late final Offline offline;

  EstadoSesion estado = EstadoSesion.iniciando;
  Perfil? perfil;

  /// Recupera una sesión guardada y la valida contra el backend.
  Future<void> restaurar() async {
    final token = await _almacen.read(key: _claveToken);
    if (token == null) {
      await _fijar(EstadoSesion.anonima, null);
      return;
    }
    api.token = token;
    try {
      final yo = await api.get('/api/auth/yo') as Map<String, dynamic>;
      await _almacen.write(key: _clavePerfil, value: jsonEncode(yo));
      await _fijar(EstadoSesion.activa, Perfil.desdeJson(yo));
    } on ApiException catch (e) {
      // Sin señal se entra con el último perfil: se trabaja con la copia local y la cola.
      final guardado = e.status == 0 ? await _almacen.read(key: _clavePerfil) : null;
      if (guardado != null) {
        await _fijar(EstadoSesion.activa, Perfil.desdeJson(jsonDecode(guardado) as Map<String, dynamic>));
        return;
      }
      if (e.status != 0) await _borrarGuardado();
      api.token = null;
      await _fijar(EstadoSesion.anonima, null);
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
    await _borrarGuardado();
    await offline.salir();
    await _fijar(EstadoSesion.anonima, null);
  }

  Future<void> _borrarGuardado() async {
    await _almacen.delete(key: _claveToken);
    await _almacen.delete(key: _clavePerfil);
  }

  /// Ajustes de la cuenta (solo ADMIN). Lanza [ApiException] si el servidor lo rechaza.
  Future<void> cambiarAjustes({required bool exigirGuiaVenta}) async {
    final yo = await api.put('/api/auth/ajustes', {'exigirGuiaVenta': exigirGuiaVenta}) as Map<String, dynamic>;
    await _almacen.write(key: _clavePerfil, value: jsonEncode(yo));
    await _fijar(EstadoSesion.activa, Perfil.desdeJson(yo));
  }

  Future<void> _guardar(Map<String, dynamic> sesion) async {
    final token = sesion['token'] as String;
    api.token = token;
    await _almacen.write(key: _claveToken, value: token);
    await _almacen.write(
      key: _clavePerfil,
      value: jsonEncode({'usuario': sesion['usuario'], 'cliente': sesion['cliente']}),
    );
    await _fijar(EstadoSesion.activa, Perfil.desdeJson(sesion));
  }

  Future<void> _fijar(EstadoSesion e, Perfil? p) async {
    final cambiaUsuario = p?.usuarioId != perfil?.usuarioId;
    estado = e;
    perfil = p;
    api.exigirGuiaVenta = p?.exigirGuiaVenta ?? false;
    notifyListeners();
    if (cambiaUsuario) await offline.usar(p?.usuarioId);
  }
}
