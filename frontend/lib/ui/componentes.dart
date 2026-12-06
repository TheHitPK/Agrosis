import 'package:flutter/material.dart';

import 'fondo_hierbas.dart';
import 'tema.dart';
import 'vidrio.dart';

/// Píldora pequeña con icono + texto (superficie, bioma, categoría...).
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.texto, {super.key, this.icono, this.color});

  final String texto;
  final IconData? icono;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      // Un solo Text: con ancho acotado (p. ej. en un Wrap) el texto largo se corta
      // con "…" en vez de desbordar; sin límite va a su tamaño natural.
      child: Text.rich(
        TextSpan(children: [
          if (icono != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(icono, size: 14, color: c)),
            ),
          TextSpan(text: texto),
        ]),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Estado vacío o de error, centrado en un panel de vidrio, con acción opcional.
class PanelEstado extends StatelessWidget {
  const PanelEstado({super.key, required this.icono, required this.titulo, required this.texto, this.accion});

  final IconData icono;
  final String titulo;
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: PanelVidrio(
          padding: const EdgeInsets.all(AgroEspacio.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 40, color: esquema.primary),
              const SizedBox(height: AgroEspacio.m),
              Text(titulo, style: t.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: AgroEspacio.s),
              Text(texto, style: t.bodyMedium?.copyWith(color: esquema.onSurfaceVariant), textAlign: TextAlign.center),
              if (accion != null) ...[const SizedBox(height: AgroEspacio.l), accion!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Error en línea dentro de un formulario. Se anuncia a lectores de pantalla.
class MensajeError extends StatelessWidget {
  const MensajeError(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: esquema.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
          border: Border.all(color: esquema.error.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 20, color: esquema.error),
            const SizedBox(width: AgroEspacio.s),
            Expanded(child: Text(texto, style: TextStyle(color: esquema.error))),
          ],
        ),
      ),
    );
  }
}

/// Botón principal que muestra un indicador mientras [cargando].
class BotonPrincipal extends StatelessWidget {
  const BotonPrincipal({super.key, required this.texto, required this.cargando, required this.alPresionar});

  final String texto;
  final bool cargando;
  final VoidCallback alPresionar;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: cargando ? null : alPresionar,
      child: cargando
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
          : Text(texto),
    );
  }
}

/// Fondo + AppBar transparente: la estructura común de las pantallas internas.
class PantallaHierbas extends StatelessWidget {
  const PantallaHierbas({
    super.key,
    required this.titulo,
    required this.cuerpo,
    this.subtitulo,
    this.acciones,
    this.botonFlotante,
  });

  final String titulo;
  final String? subtitulo;
  final Widget cuerpo;
  final List<Widget>? acciones;
  final Widget? botonFlotante;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      floatingActionButton: botonFlotante,
      appBar: AppBar(
        actions: acciones,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: t.titleMedium, overflow: TextOverflow.ellipsis),
            if (subtitulo != null)
              Text(subtitulo!,
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
      body: FondoHierbas(child: SafeArea(child: cuerpo)),
    );
  }
}

/// Campo de formulario que abre el selector de fecha.
class CampoFecha extends StatelessWidget {
  const CampoFecha({
    super.key,
    required this.etiqueta,
    required this.valor,
    required this.alCambiar,
    this.primera,
    this.ultima,
    this.error,
    this.opcional = false,
  });

  final String etiqueta;
  final DateTime? valor;
  final ValueChanged<DateTime?> alCambiar;
  final DateTime? primera;
  final DateTime? ultima;
  final String? error;
  final bool opcional;

  Future<void> _elegir(BuildContext context) async {
    final hoy = DateTime.now();
    final ultimaFecha = ultima ?? hoy;
    final elegido = await showDatePicker(
      context: context,
      initialDate: valor ?? (ultimaFecha.isBefore(hoy) ? ultimaFecha : hoy),
      firstDate: primera ?? DateTime(hoy.year - 30),
      lastDate: ultimaFecha,
      helpText: etiqueta,
    );
    if (elegido != null) alCambiar(elegido);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _elegir(context),
      borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
      child: InputDecorator(
        isEmpty: valor == null,
        decoration: InputDecoration(
          labelText: etiqueta,
          errorText: error,
          suffixIcon: opcional && valor != null
              ? IconButton(
                  tooltip: 'Quitar fecha',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => alCambiar(null),
                )
              : const Icon(Icons.calendar_today_outlined, size: 20),
        ),
        child: Text(valor == null ? '' : formatearFecha(valor!)),
      ),
    );
  }
}

/// Superficie translúcida SIN desenfoque, para filas de listas largas
/// (el BackdropFilter por fila sería caro con cientos de animales).
class FilaTranslucida extends StatelessWidget {
  const FilaTranslucida({super.key, required this.child, this.alTocar});

  final Widget child;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final forma = BorderRadius.circular(AgroEspacio.radioCampo + 2);
    return Material(
      color: oscuro ? const Color(0xFF16221A).withValues(alpha: 0.78) : Colors.white.withValues(alpha: 0.66),
      shape: RoundedRectangleBorder(
        borderRadius: forma,
        side: BorderSide(color: oscuro ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: alTocar, child: child),
    );
  }
}

// ---------------------------------------------------------------------------
// Formato (es-VE, sin depender de intl)
// ---------------------------------------------------------------------------

String dosDigitos(int n) => n.toString().padLeft(2, '0');

/// 2026-12-02 -> "02/12/2026"
String formatearFecha(DateTime d) {
  final l = d.toLocal();
  return '${dosDigitos(l.day)}/${dosDigitos(l.month)}/${l.year}';
}

/// 1234.5 -> "1.234,5"
String formatearNumero(num v, {int decimales = 1}) {
  final negativo = v < 0;
  final abs = v.abs();
  final factor = List.filled(decimales, 10).fold<int>(1, (a, b) => a * b);
  final redondeado = (abs * factor).round();
  final entero = redondeado ~/ factor;
  final frac = redondeado % factor;
  final miles = entero.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  var texto = miles;
  if (decimales > 0 && frac != 0) {
    texto += ',${frac.toString().padLeft(decimales, '0').replaceFirst(RegExp(r'0+$'), '')}';
  }
  return negativo ? '-$texto' : texto;
}

/// Monto con 2 decimales fijos: 284.8 -> "284,80"; 1234567 -> "1.234.567,00".
String formatearMonto(num v) {
  final negativo = v < 0;
  final centavos = (v.abs() * 100).round();
  final miles = (centavos ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  final texto = '$miles,${(centavos % 100).toString().padLeft(2, '0')}';
  return negativo ? '-$texto' : texto;
}

final _milesConPunto = RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$');

/// Lee un número escrito a la venezolana o a la inglesa:
/// "1.234,5" -> 1234.5 · "1.500" -> 1500 · "0.5" -> 0.5 · "12,75" -> 12.75 · "" -> null.
double? leerNumero(String texto) {
  var s = texto.trim().replaceAll(' ', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (_milesConPunto.hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  return double.tryParse(s);
}

/// 14 meses -> "1 año 2 meses"
String formatearEdad(int meses) {
  if (meses < 1) return 'menos de 1 mes';
  final anios = meses ~/ 12;
  final resto = meses % 12;
  final partes = <String>[
    if (anios > 0) '$anios ${anios == 1 ? 'año' : 'años'}',
    if (resto > 0) '$resto ${resto == 1 ? 'mes' : 'meses'}',
  ];
  return partes.join(' ');
}
