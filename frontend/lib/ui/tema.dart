import 'package:flutter/material.dart';

/// Tokens de diseño: sobrio, verde hierba, vidrio esmerilado.
/// El modo claro/oscuro sigue al sistema (ThemeMode.system).
abstract final class AgroColores {
  // Claro
  static const hierba = Color(0xFF2F6B3A); // primario — contraste 6.4:1 sobre blanco
  static const hierbaSuave = Color(0xFFDCEBD9);
  static const fondoClaro = Color(0xFFF3F5EF);
  static const tintaClara = Color(0xFF1B231D);
  static const tintaSecundariaClara = Color(0xFF55615A);

  // Oscuro
  static const hierbaNoche = Color(0xFF9CCF9F); // primario sobre fondo oscuro — 9:1
  static const fondoOscuro = Color(0xFF0E1511);
  static const tintaOscura = Color(0xFFE6ECE5);
  static const tintaSecundariaOscura = Color(0xFFA3B0A6);

  static const error = Color(0xFFB3261E);
  static const errorNoche = Color(0xFFF2B8B5);
}

abstract final class AgroEspacio {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 32.0;
  static const radio = 20.0;
  static const radioCampo = 14.0;
}

ThemeData agroTema(Brightness brillo) {
  final oscuro = brillo == Brightness.dark;
  final esquema = ColorScheme.fromSeed(
    seedColor: AgroColores.hierba,
    brightness: brillo,
  ).copyWith(
    primary: oscuro ? AgroColores.hierbaNoche : AgroColores.hierba,
    onPrimary: oscuro ? AgroColores.fondoOscuro : Colors.white,
    surface: oscuro ? AgroColores.fondoOscuro : AgroColores.fondoClaro,
    onSurface: oscuro ? AgroColores.tintaOscura : AgroColores.tintaClara,
    onSurfaceVariant: oscuro ? AgroColores.tintaSecundariaOscura : AgroColores.tintaSecundariaClara,
    error: oscuro ? AgroColores.errorNoche : AgroColores.error,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: esquema, brightness: brillo);
  final texto = base.textTheme.apply(
    bodyColor: esquema.onSurface,
    displayColor: esquema.onSurface,
  );

  final bordeCampo = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
    borderSide: BorderSide(color: esquema.onSurface.withValues(alpha: 0.14)),
  );

  return base.copyWith(
    scaffoldBackgroundColor: esquema.surface,
    textTheme: texto.copyWith(
      headlineSmall: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3),
      titleMedium: texto.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: texto.bodyMedium?.copyWith(height: 1.45),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: esquema.onSurface,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: esquema.surface.withValues(alpha: oscuro ? 0.35 : 0.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: AgroEspacio.m, vertical: 14),
      border: bordeCampo,
      enabledBorder: bordeCampo,
      focusedBorder: bordeCampo.copyWith(borderSide: BorderSide(color: esquema.primary, width: 1.6)),
      errorBorder: bordeCampo.copyWith(borderSide: BorderSide(color: esquema.error)),
      focusedErrorBorder: bordeCampo.copyWith(borderSide: BorderSide(color: esquema.error, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AgroEspacio.radioCampo)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
