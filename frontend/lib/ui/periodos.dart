import 'componentes.dart';

/// Agrupación temporal de los reportes (espejo de reportes.Periodo del backend).
enum Periodo {
  semana('SEMANA', 'Semanas', 'semana'),
  mes('MES', 'Meses', 'mes'),
  anio('ANIO', 'Años', 'año');

  const Periodo(this.codigo, this.etiqueta, this.singular);
  final String codigo;
  final String etiqueta;
  final String singular;
}

const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _mesesLargos = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// Etiqueta corta para el eje: "13/04", "abr" ("ene 26" en enero), "2026".
String etiquetaCorta(Periodo p, DateTime d) => switch (p) {
      Periodo.semana => '${dosDigitos(d.day)}/${dosDigitos(d.month)}',
      Periodo.mes => d.month == 1 ? '${_meses[0]} ${d.year % 100}' : _meses[d.month - 1],
      Periodo.anio => '${d.year}',
    };

/// Etiqueta completa: "semana del 13/04/2026", "abril 2026", "2026".
String etiquetaLarga(Periodo p, DateTime d) => switch (p) {
      Periodo.semana => 'semana del ${formatearFecha(d)}',
      Periodo.mes => '${_mesesLargos[d.month - 1]} ${d.year}',
      Periodo.anio => '${d.year}',
    };

String capitalizar(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
