import 'dart:math';

final _aleatorio = Random.secure();

/// UUID v4. Lo usa la app para fijar el id de un evento antes de enviarlo,
/// de modo que reintentar el envío (o sincronizar offline) no lo duplique.
String uuidV4() {
  final b = List<int>.generate(16, (_) => _aleatorio.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
