import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Fondo de la app: degradado suave, dos halos de luz verde (le dan al vidrio
/// algo que desenfocar) y una franja de hierba con un par de ramitas al pie.
/// Estático y determinista: sin animaciones, se ve igual en cada pantalla.
class FondoHierbas extends StatelessWidget {
  const FondoHierbas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: _PintorHierbas(oscuro: oscuro)),
        ),
        child,
      ],
    );
  }
}

class _PintorHierbas extends CustomPainter {
  _PintorHierbas({required this.oscuro});

  final bool oscuro;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Degradado base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: oscuro
              ? const [Color(0xFF101A14), Color(0xFF0B120E)]
              : const [Color(0xFFF4F7F1), Color(0xFFE4EDDF)],
        ).createShader(rect),
    );

    // 2. Halos de luz
    _halo(canvas, Offset(size.width * 0.85, size.height * 0.12), size.shortestSide * 0.55,
        oscuro ? const Color(0xFF2F6B3A).withValues(alpha: 0.35) : const Color(0xFFB9DDB0).withValues(alpha: 0.55));
    _halo(canvas, Offset(size.width * 0.08, size.height * 0.55), size.shortestSide * 0.45,
        oscuro ? const Color(0xFF3E5E2C).withValues(alpha: 0.25) : const Color(0xFFE6E2B5).withValues(alpha: 0.45));

    // 3. Hierba: tres capas, de atrás (clara, translúcida) hacia adelante.
    final alto = math.min(size.height * 0.2, 170.0);
    final capas = oscuro
        ? const [Color(0x332F5A37), Color(0x553A6B42), Color(0x88274A2D)]
        : const [Color(0x337FA872), Color(0x5562935A), Color(0x88457A44)];
    for (var i = 0; i < capas.length; i++) {
      _capaHierba(canvas, size, alto * (0.65 + i * 0.18), capas[i], semilla: 11 + i * 7, densidad: 0.11 - i * 0.02);
    }

    // 4. Ramitas de hierba aromática en las esquinas.
    final colorRamita = oscuro ? const Color(0x664F8A57) : const Color(0x664A7F45);
    _ramita(canvas, Offset(size.width * 0.06, size.height), alto * 1.35, -0.12, colorRamita);
    _ramita(canvas, Offset(size.width * 0.93, size.height), alto * 1.15, 0.16, colorRamita);
  }

  void _halo(Canvas canvas, Offset centro, double radio, Color color) {
    canvas.drawCircle(
      centro,
      radio,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: centro, radius: radio)),
    );
  }

  void _capaHierba(Canvas canvas, Size size, double alto, Color color,
      {required int semilla, required double densidad}) {
    final rnd = math.Random(semilla);
    final pintura = Paint()..color = color;
    final cantidad = (size.width * densidad).clamp(20, 400).toInt();
    final base = size.height;

    for (var i = 0; i < cantidad; i++) {
      final x = rnd.nextDouble() * size.width;
      final h = alto * (0.45 + rnd.nextDouble() * 0.55);
      final ancho = 3.0 + rnd.nextDouble() * 4.0;
      final inclinacion = (rnd.nextDouble() - 0.5) * h * 0.5;

      final hoja = Path()
        ..moveTo(x - ancho / 2, base)
        ..quadraticBezierTo(x - ancho / 4 + inclinacion * 0.3, base - h * 0.55, x + inclinacion, base - h)
        ..quadraticBezierTo(x + ancho / 4 + inclinacion * 0.3, base - h * 0.55, x + ancho / 2, base)
        ..close();
      canvas.drawPath(hoja, pintura);
    }
  }

  /// Tallo curvo con hojas ovaladas alternas (estilo romero/albahaca, muy simplificado).
  void _ramita(Canvas canvas, Offset base, double alto, double curva, Color color) {
    final tallo = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final hojas = Paint()..color = color;

    final tope = base + Offset(alto * curva * 2, -alto);
    final control = base + Offset(alto * curva * -0.6, -alto * 0.55);
    canvas.drawPath(
      Path()
        ..moveTo(base.dx, base.dy)
        ..quadraticBezierTo(control.dx, control.dy, tope.dx, tope.dy),
      tallo,
    );

    const pares = 6;
    for (var i = 1; i <= pares; i++) {
      final t = i / (pares + 1);
      final p = _bezier(base, control, tope, t);
      final tangente = _bezierDerivada(base, control, tope, t);
      final angulo = math.atan2(tangente.dy, tangente.dx);
      final largo = alto * 0.16 * (1 - t * 0.5);
      for (final lado in const [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(p.dx, p.dy);
        canvas.rotate(angulo + lado * 0.9);
        canvas.drawOval(Rect.fromLTWH(0, -largo * 0.18, largo, largo * 0.36), hojas);
        canvas.restore();
      }
    }
  }

  Offset _bezier(Offset a, Offset c, Offset b, double t) {
    final u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }

  Offset _bezierDerivada(Offset a, Offset c, Offset b, double t) {
    return (c - a) * (2 * (1 - t)) + (b - c) * (2 * t);
  }

  @override
  bool shouldRepaint(_PintorHierbas old) => old.oscuro != oscuro;
}
