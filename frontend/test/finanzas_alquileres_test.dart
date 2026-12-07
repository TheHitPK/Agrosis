import 'package:agro_app/features/finanzas/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('un periodo con solo alquileres cuenta como movimiento y da el neto', () {
    final p = PeriodoFinanciero.desdeJson(const {
      'inicio': '2026-12-01', 'gastosUsd': 0, 'ventasUsd': 0, 'balanceUsd': 130, 'cabezasVendidas': 0,
      'kgVendidos': 0, 'ventasSinPrecio': 0, 'gastosPorCategoria': <String, dynamic>{},
      'alquileresCobradosUsd': 280, 'alquileresPagadosUsd': 150,
    });
    expect(p.tieneMovimiento, isTrue);
    expect(p.alquileresNetoUsd, 130);

    // Respuestas viejas (sin los campos) siguen leyéndose.
    final viejo = PeriodoFinanciero.desdeJson(const {
      'inicio': '2026-11-01', 'gastosUsd': 0, 'ventasUsd': 0, 'balanceUsd': 0, 'cabezasVendidas': 0,
      'kgVendidos': 0, 'ventasSinPrecio': 0, 'gastosPorCategoria': <String, dynamic>{},
    });
    expect(viejo.tieneMovimiento, isFalse);
  });
}
