import 'dart:ui';

import 'package:flutter/material.dart';

import 'tema.dart';

/// Panel de vidrio esmerilado: desenfoque del fondo + relleno translúcido +
/// borde fino. Úsalo con moderación (tarjetas y paneles principales), no
/// para cada elemento: el vidrio pierde efecto si todo es vidrio.
class PanelVidrio extends StatelessWidget {
  const PanelVidrio({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AgroEspacio.l),
    this.radio = AgroEspacio.radio,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final forma = BorderRadius.circular(radio);

    return ClipRRect(
      borderRadius: forma,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: forma,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: forma,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: oscuro
                      ? [const Color(0xFF1C2A21).withValues(alpha: 0.62), const Color(0xFF121C16).withValues(alpha: 0.48)]
                      : [Colors.white.withValues(alpha: 0.72), Colors.white.withValues(alpha: 0.50)],
                ),
                border: Border.all(
                  color: oscuro ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.75),
                ),
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
