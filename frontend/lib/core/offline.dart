import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// Registro hecho sin señal, guardado en el teléfono hasta poder enviarlo.
class Pendiente {
  const Pendiente({
    required this.id,
    required this.usuario,
    required this.ruta,
    required this.cuerpo,
    required this.descripcion,
    required this.creadoEn,
    this.animalId,
    this.error,
  });

  final String id;
  final String usuario;
  final String ruta;
  final Map<String, dynamic> cuerpo;

  /// En palabras del usuario: "Pesada · V-101 · 450 kg".
  final String descripcion;
  final DateTime creadoEn;

  /// Para mostrarlo en la ficha del animal mientras no se envía.
  final String? animalId;

  /// Motivo del rechazo del servidor. Null = todavía en cola.
  final String? error;

  bool get rechazado => error != null;
}

/// Dónde se guardan la copia de lectura y la cola. Drift en el teléfono y el
/// escritorio; en memoria en web y en los tests.
abstract class AlmacenLocal {
  Future<({String cuerpo, DateTime guardadoEn})?> leerCache(String usuario, String ruta);
  Future<void> guardarCache(String usuario, String ruta, String cuerpo);
  Future<void> borrarCache(String usuario);
  Future<void> encolar(Pendiente p);
  /// Del usuario, en el orden en que se registraron.
  Future<List<Pendiente>> pendientes(String usuario);
  Future<void> quitar(String id);
  Future<void> rechazar(String id, String error);
}

class AlmacenMemoria implements AlmacenLocal {
  final _cache = <String, ({String cuerpo, DateTime guardadoEn})>{};
  final _cola = <String, Pendiente>{};

  @override
  Future<({String cuerpo, DateTime guardadoEn})?> leerCache(String usuario, String ruta) async =>
      _cache['$usuario|$ruta'];

  @override
  Future<void> guardarCache(String usuario, String ruta, String cuerpo) async =>
      _cache['$usuario|$ruta'] = (cuerpo: cuerpo, guardadoEn: DateTime.now());

  @override
  Future<void> borrarCache(String usuario) async => _cache.removeWhere((k, _) => k.startsWith('$usuario|'));

  @override
  Future<void> encolar(Pendiente p) async => _cola[p.id] = p;

  @override
  Future<List<Pendiente>> pendientes(String usuario) async =>
      _cola.values.where((p) => p.usuario == usuario).toList()..sort((a, b) => a.creadoEn.compareTo(b.creadoEn));

  @override
  Future<void> quitar(String id) async => _cola.remove(id);

  @override
  Future<void> rechazar(String id, String error) async {
    final p = _cola[id];
    if (p == null) return;
    _cola[id] = Pendiente(
      id: p.id, usuario: p.usuario, ruta: p.ruta, cuerpo: p.cuerpo, descripcion: p.descripcion,
      creadoEn: p.creadoEn, animalId: p.animalId, error: error,
    );
  }
}

/// Resultado de un envío que puede quedar en cola.
sealed class Envio {
  const Envio();
}

class Enviado extends Envio {
  const Enviado(this.respuesta);
  final dynamic respuesta;
}

class EnCola extends Envio {
  const EnCola();
}

/// Trabajo sin conexión: copia local de lo leído y cola de lo registrado.
///
/// Solo pasan por la cola los registros que el backend acepta repetidos sin
/// duplicar (llevan su propio id: eventos del animal, aplicaciones sanitarias).
class Offline extends ChangeNotifier {
  Offline(this.api, this.almacen, {this.reintento = const Duration(seconds: 30)}) {
    api.offline = this;
  }

  final ApiClient api;
  final AlmacenLocal almacen;
  /// Cada cuánto se reintenta enviar la cola.
  final Duration reintento;

  String? _usuario;
  Timer? _timer;
  bool _sincronizando = false;

  /// La última petición no llegó al servidor.
  bool sinConexion = false;

  /// Fecha de la copia local que se está mostrando (null = datos al día).
  DateTime? copiaDel;

  List<Pendiente> cola = const [];

  int get porEnviar => cola.where((p) => !p.rechazado).length;
  List<Pendiente> get rechazados => cola.where((p) => p.rechazado).toList();
  List<Pendiente> deAnimal(String animalId) => cola.where((p) => p.animalId == animalId).toList();

  /// Al iniciar sesión: carga la cola de ese usuario e intenta enviarla.
  Future<void> usar(String? usuario) async {
    _usuario = usuario;
    _timer?.cancel();
    cola = usuario == null ? const [] : await almacen.pendientes(usuario);
    sinConexion = false;
    copiaDel = null;
    notifyListeners();
    if (usuario != null) unawaited(sincronizar());
  }

  /// Al cerrar sesión: la copia de lectura se borra; la cola se conserva para
  /// cuando ese usuario vuelva a entrar.
  Future<void> salir() async {
    final u = _usuario;
    if (u != null) await almacen.borrarCache(u);
    await usar(null);
  }

  /// GET con copia local: sin señal devuelve lo último que se vio.
  Future<dynamic> leer(String ruta) async {
    final u = _usuario;
    try {
      final r = await api.get(ruta);
      if (u != null) await almacen.guardarCache(u, ruta, jsonEncode(r));
      return r;
    } on ApiException catch (e) {
      if (e.status != 0 || u == null) rethrow;
      final copia = await almacen.leerCache(u, ruta);
      if (copia == null) rethrow;
      copiaDel = copia.guardadoEn;
      notifyListeners();
      return jsonDecode(copia.cuerpo);
    }
  }

  /// POST que, sin señal, queda guardado en el teléfono. [cuerpo] debe llevar
  /// su id (`id` o `loteId`) para que el reintento no duplique.
  Future<Envio> enviar(String ruta, Map<String, dynamic> cuerpo,
      {required String descripcion, String? animalId}) async {
    try {
      return Enviado(await api.post(ruta, cuerpo));
    } on ApiException catch (e) {
      final u = _usuario;
      if (e.status != 0 || u == null) rethrow;
      final id = (cuerpo['id'] ?? cuerpo['loteId']) as String;
      final p = Pendiente(
        id: id, usuario: u, ruta: ruta, cuerpo: cuerpo, descripcion: descripcion,
        creadoEn: DateTime.now(), animalId: animalId,
      );
      await almacen.encolar(p);
      cola = [...cola.where((x) => x.id != id), p];
      _programar();
      notifyListeners();
      return const EnCola();
    }
  }

  /// La API avisa de cada petición: así se sabe cuándo se fue o volvió la señal.
  void registrarConexion({required bool ok}) {
    if (!ok) {
      if (sinConexion) return;
      sinConexion = true;
      notifyListeners();
      return;
    }
    if (!sinConexion && copiaDel == null) return;
    final volvio = sinConexion;
    sinConexion = false;
    copiaDel = null;
    notifyListeners();
    if (volvio && porEnviar > 0) unawaited(sincronizar());
  }

  /// Envía la cola en orden. Se detiene si no hay señal; lo que el servidor
  /// rechaza (dato inválido, animal vendido…) queda aparte con el motivo.
  Future<void> sincronizar() async {
    final u = _usuario;
    if (u == null || _sincronizando) return;
    _sincronizando = true;
    try {
      for (final p in await almacen.pendientes(u)) {
        if (p.rechazado) continue;
        try {
          await api.post(p.ruta, p.cuerpo);
          await almacen.quitar(p.id);
        } on ApiException catch (e) {
          if (e.status == 0 || e.status == 401 || e.status >= 500) break;
          await almacen.rechazar(p.id, e.mensaje);
        }
      }
      if (_usuario == u) cola = await almacen.pendientes(u);
    } finally {
      _sincronizando = false;
    }
    _programar();
    notifyListeners();
  }

  Future<void> descartar(String id) async {
    await almacen.quitar(id);
    cola = cola.where((p) => p.id != id).toList();
    notifyListeners();
  }

  void _programar() {
    _timer?.cancel();
    if (porEnviar > 0) _timer = Timer(reintento, () => unawaited(sincronizar()));
  }

  bool _desechado = false;

  /// Un envío en curso puede terminar después de cerrar la app (o el test).
  @override
  void notifyListeners() {
    if (!_desechado) super.notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _timer?.cancel();
    super.dispose();
  }
}
