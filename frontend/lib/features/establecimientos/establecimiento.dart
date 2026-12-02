class TipoBioma {
  const TipoBioma(this.id, this.nombre);

  factory TipoBioma.desdeJson(Map<String, dynamic> j) => TipoBioma(j['id'] as int, j['nombre'] as String);

  final int id;
  final String nombre;
}

class Establecimiento {
  const Establecimiento({
    required this.id,
    required this.nombre,
    this.bioma,
    this.estado,
    this.municipio,
    this.superficieHa,
    this.codigoRunsai,
  });

  factory Establecimiento.desdeJson(Map<String, dynamic> j) => Establecimiento(
        id: j['id'] as String,
        nombre: j['nombre'] as String,
        bioma: j['tipoBioma'] == null ? null : TipoBioma.desdeJson(j['tipoBioma'] as Map<String, dynamic>),
        estado: j['estado'] as String?,
        municipio: j['municipio'] as String?,
        superficieHa: (j['superficieHa'] as num?)?.toDouble(),
        codigoRunsai: j['codigoRunsai'] as String?,
      );

  final String id;
  final String nombre;
  final TipoBioma? bioma;
  final String? estado;
  final String? municipio;
  final double? superficieHa;
  final String? codigoRunsai;

  String? get ubicacionTexto {
    final partes = [municipio, estado].whereType<String>().where((s) => s.isNotEmpty);
    return partes.isEmpty ? null : partes.join(', ');
  }
}

/// Entidades federales de Venezuela (para el selector de estado).
const estadosVenezuela = [
  'Amazonas', 'Anzoátegui', 'Apure', 'Aragua', 'Barinas', 'Bolívar', 'Carabobo', 'Cojedes',
  'Delta Amacuro', 'Distrito Capital', 'Falcón', 'Guárico', 'La Guaira', 'Lara', 'Mérida',
  'Miranda', 'Monagas', 'Nueva Esparta', 'Portuguesa', 'Sucre', 'Táchira', 'Trujillo',
  'Yaracuy', 'Zulia', 'Dependencias Federales',
];

/// 1500.5 -> "1.500,5" (formato venezolano, sin depender de intl).
String formatearHa(double v) {
  final entero = v.truncate();
  final decimales = ((v - entero) * 100).round();
  final miles = entero.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  if (decimales == 0) return '$miles ha';
  final dec = decimales % 10 == 0 ? '${decimales ~/ 10}' : decimales.toString().padLeft(2, '0');
  return '$miles,$dec ha';
}
