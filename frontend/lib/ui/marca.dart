import 'package:flutter/material.dart';

/// Isotipo + nombre. Discreto: una hoja dentro de un círculo verde suave.
class Marca extends StatelessWidget {
  const Marca({super.key, this.tamano = 44, this.conNombre = true});

  final double tamano;
  final bool conNombre;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final icono = Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: esquema.primary.withValues(alpha: 0.12),
        border: Border.all(color: esquema.primary.withValues(alpha: 0.25)),
      ),
      child: Icon(Icons.eco_rounded, color: esquema.primary, size: tamano * 0.55),
    );
    if (!conNombre) return icono;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icono,
        const SizedBox(width: 12),
        Text(
          'Agrosis',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
        ),
      ],
    );
  }
}
