import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'offline.dart';

/// URL del backend. Sobrescribible con `--dart-define=API_URL=https://...`.
/// En el emulador Android, `localhost` del host es 10.0.2.2.
String urlApiPorDefecto() {
  const definida = String.fromEnvironment('API_URL');
  if (definida.isNotEmpty) return definida;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:8080';
  return 'http://localhost:8080';
}

class ApiException implements Exception {
  ApiException(this.status, this.mensaje);

  /// 0 = sin conexión.
  final int status;
  final String mensaje;

  @override
  String toString() => mensaje;
}

class ApiClient {
  ApiClient({String? baseUrl, http.Client? cliente})
      : baseUrl = baseUrl ?? urlApiPorDefecto(),
        _http = cliente ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  String? token;

  /// Ajuste de la cuenta (lo fija la sesión): las ventas piden la guía SIGMAV.
  /// Vive aquí porque todos los formularios de venta reciben el cliente de la API.
  bool exigirGuiaVenta = false;

  /// Se invoca cuando el servidor responde 401 con un token puesto (sesión vencida).
  VoidCallback? alExpirarSesion;

  /// Copia local y cola sin conexión (la fija [Offline]).
  Offline? offline;

  /// GET que, sin señal, devuelve la última copia guardada (si hay [offline]).
  Future<dynamic> leer(String ruta) => offline?.leer(ruta) ?? get(ruta);

  /// POST que, sin señal, queda en la cola del teléfono. Solo para registros
  /// idempotentes (el cuerpo lleva `id` o `loteId`).
  Future<Envio> enviarConCola(String ruta, Map<String, dynamic> cuerpo,
      {required String descripcion, String? animalId}) async {
    final o = offline;
    if (o == null) return Enviado(await post(ruta, cuerpo));
    return o.enviar(ruta, cuerpo, descripcion: descripcion, animalId: animalId);
  }

  Future<dynamic> get(String ruta) => _enviar(() => _http.get(_uri(ruta), headers: _cabeceras()));

  Future<dynamic> post(String ruta, Map<String, dynamic> cuerpo) =>
      _enviar(() => _http.post(_uri(ruta), headers: _cabeceras(), body: jsonEncode(cuerpo)));

  Future<dynamic> put(String ruta, Map<String, dynamic> cuerpo) =>
      _enviar(() => _http.put(_uri(ruta), headers: _cabeceras(), body: jsonEncode(cuerpo)));

  /// Descarga binaria (fotos). Las imágenes van con el token, por eso no se usa Image.network.
  Future<Uint8List> bytes(String ruta) async {
    final http.Response r;
    try {
      r = await _http.get(_uri(ruta), headers: {if (token != null) 'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException(0, 'No se pudo descargar la imagen.');
    }
    if (r.statusCode == 200) return r.bodyBytes;
    if (r.statusCode == 401 && token != null) alExpirarSesion?.call();
    throw ApiException(r.statusCode, 'No se pudo descargar la imagen (${r.statusCode}).');
  }

  /// Sube un archivo como multipart/form-data en el campo [campo].
  Future<dynamic> subir(String ruta, String campo, Uint8List datos, String nombreArchivo) =>
      _enviar(() async {
        final pedido = http.MultipartRequest('POST', _uri(ruta))
          ..headers.addAll({
            'Accept': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          })
          ..files.add(http.MultipartFile.fromBytes(campo, datos, filename: nombreArchivo));
        return http.Response.fromStream(await _http.send(pedido));
      }, espera: const Duration(seconds: 90));

  Uri _uri(String ruta) => Uri.parse('$baseUrl$ruta');

  Map<String, String> _cabeceras() => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> _enviar(Future<http.Response> Function() peticion,
      {Duration espera = const Duration(seconds: 20)}) async {
    final http.Response r;
    try {
      r = await peticion().timeout(espera);
    } on TimeoutException {
      offline?.registrarConexion(ok: false);
      throw ApiException(0, 'El servidor tardó demasiado en responder. Intenta de nuevo.');
    } catch (_) {
      offline?.registrarConexion(ok: false);
      throw ApiException(0, 'No se pudo conectar con el servidor. Revisa tu conexión.');
    }
    offline?.registrarConexion(ok: true);

    final cuerpo = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 200 && r.statusCode < 300) return cuerpo;

    if (r.statusCode == 401 && token != null) alExpirarSesion?.call();
    throw ApiException(r.statusCode, _mensaje(r.statusCode, cuerpo));
  }

  /// Usa el `detail` del ProblemDetail (RFC 9457) si el backend lo envía.
  String _mensaje(int status, dynamic cuerpo) {
    final detalle = cuerpo is Map ? cuerpo['detail'] as String? : null;
    if (detalle != null && detalle.isNotEmpty && !detalle.startsWith('Invalid request')) return detalle;
    return switch (status) {
      400 => 'Revisa los datos ingresados.',
      401 => 'Tu sesión no es válida. Inicia sesión de nuevo.',
      403 => 'No tienes permiso para esta acción.',
      404 => 'No encontrado.',
      409 => 'Ese registro ya existe.',
      _ => 'Ocurrió un error inesperado ($status).',
    };
  }
}
