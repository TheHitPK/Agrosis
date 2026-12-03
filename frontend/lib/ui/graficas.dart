import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tema.dart';

/// Colores de las gráficas, validados con el validador de paleta (dataviz):
/// claro sobre #F7F9F4 y oscuro sobre #172219. El tono "pasado" queda bajo 3:1
/// de contraste, por eso cada gráfica lleva etiqueta en el periodo actual y
/// una vista de tabla equivalente.
class ColoresGrafica {
  const ColoresGrafica._(this.serie, this.pasado, this.grilla, this.texto, this.superficie);

  factory ColoresGrafica.de(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final esquema = Theme.of(context).colorScheme;
    return ColoresGrafica._(
      oscuro ? const Color(0xFF5DB06B) : const Color(0xFF23743A),
      oscuro ? const Color(0xFF2F6F3E) : const Color(0xFF5FA36A),
      esquema.onSurface.withValues(alpha: oscuro ? 0.10 : 0.08),
      esquema.onSurfaceVariant,
      oscuro ? const Color(0xFF172219) : const Color(0xFFF7F9F4),
    );
  }

  /// Serie principal / periodo actual.
  final Color serie;

  /// Periodos anteriores (de-énfasis).
  final Color pasado;
  final Color grilla;

  /// Texto de ejes y etiquetas: nunca el color de la serie.
  final Color texto;

  /// Color del anillo de los puntos y del hueco entre marcas.
  final Color superficie;
}

/// Un punto de una serie. [x] es numérico (índice de periodo o días).
class PuntoGrafica {
  const PuntoGrafica(this.x, this.y);
  final double x;
  final double y;
}

// ---------------------------------------------------------------------------
// Columnas (una serie, admite negativos)
// ---------------------------------------------------------------------------

/// Columnas por periodo. La última con valor es el "periodo actual" (acento +
/// etiqueta); las demás van en el tono de de-énfasis. Null = periodo sin datos.
class GraficaColumnas extends StatefulWidget {
  const GraficaColumnas({
    super.key,
    required this.valores,
    required this.etiquetas,
    required this.formatearValor,
    required this.tooltip,
    required this.descripcion,
    this.alto = 220,
  });

  final List<double?> valores;
  final List<String> etiquetas;
  final String Function(double) formatearValor;

  /// Líneas del tooltip para la columna i (la primera va en negrita).
  final List<String> Function(int i) tooltip;

  /// Resumen para lectores de pantalla.
  final String descripcion;
  final double alto;

  @override
  State<GraficaColumnas> createState() => _GraficaColumnasState();
}

class _GraficaColumnasState extends State<GraficaColumnas> {
  int? _sel;

  int? get _actual {
    for (var i = widget.valores.length - 1; i >= 0; i--) {
      if (widget.valores[i] != null) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresGrafica.de(context);
    final n = widget.valores.length;
    return _MarcoInteractivo(
      alto: widget.alto,
      descripcion: widget.descripcion,
      cantidad: n,
      seleccion: _sel,
      alSeleccionar: (i) => setState(() => _sel = i),
      indiceEn: (dx, ancho) {
        final area = ancho - _Ejes.izquierda - _Ejes.derecha;
        final i = ((dx - _Ejes.izquierda) / (area / n)).floor();
        return (i >= 0 && i < n) ? i : null;
      },
      xDe: (i, ancho) {
        final area = ancho - _Ejes.izquierda - _Ejes.derecha;
        return _Ejes.izquierda + area / n * (i + 0.5);
      },
      tooltip: (i) => widget.valores[i] == null ? null : widget.tooltip(i),
      pintor: _PintorColumnas(
        valores: widget.valores,
        etiquetas: widget.etiquetas,
        formatear: widget.formatearValor,
        actual: _actual,
        sel: _sel,
        colores: colores,
        estiloTexto: Theme.of(context).textTheme.labelSmall!,
      ),
    );
  }
}

class _PintorColumnas extends CustomPainter {
  _PintorColumnas({
    required this.valores,
    required this.etiquetas,
    required this.formatear,
    required this.actual,
    required this.sel,
    required this.colores,
    required this.estiloTexto,
  });

  final List<double?> valores;
  final List<String> etiquetas;
  final String Function(double) formatear;
  final int? actual;
  final int? sel;
  final ColoresGrafica colores;
  final TextStyle estiloTexto;

  @override
  void paint(Canvas canvas, Size size) {
    final datos = valores.whereType<double>();
    final minV = math.min(0.0, datos.isEmpty ? 0.0 : datos.reduce(math.min));
    final maxV = math.max(0.0, datos.isEmpty ? 1.0 : datos.reduce(math.max));
    final ejes = _Ejes(size, ticksBonitos(minV, maxV == minV ? minV + 1 : maxV), colores, estiloTexto, formatear);
    ejes.pintarGrilla(canvas);
    ejes.pintarEtiquetasX(canvas, etiquetas);

    final slot = ejes.ancho / valores.length;
    final anchoBarra = math.min(24.0, slot * 0.62);
    final cero = ejes.yDe(0);

    for (var i = 0; i < valores.length; i++) {
      final v = valores[i];
      if (v == null) continue;
      final cx = ejes.izq + slot * (i + 0.5);
      final y = ejes.yDe(v);
      final esActual = i == actual;
      final positivo = v >= 0;
      final rect = Rect.fromLTRB(cx - anchoBarra / 2, math.min(y, cero), cx + anchoBarra / 2, math.max(y, cero));
      if (rect.height < 0.5) continue;
      const r = Radius.circular(4);
      final barra = RRect.fromRectAndCorners(
        rect,
        topLeft: positivo ? r : Radius.zero,
        topRight: positivo ? r : Radius.zero,
        bottomLeft: positivo ? Radius.zero : r,
        bottomRight: positivo ? Radius.zero : r,
      );
      final atenuar = sel != null && sel != i;
      final color = (esActual ? colores.serie : colores.pasado).withValues(alpha: atenuar ? 0.55 : 1);
      canvas.drawRRect(barra, Paint()..color = color);

      if (esActual) {
        final tp = _texto(formatear(v), estiloTexto.copyWith(color: colores.texto, fontWeight: FontWeight.w600));
        final ty = positivo ? rect.top - tp.height - 4 : rect.bottom + 4;
        tp.paint(canvas, Offset(cx - tp.width / 2, ty));
      }
    }
    // Línea base en cero, un poco más marcada que la grilla.
    canvas.drawLine(Offset(ejes.izq, cero), Offset(ejes.izq + ejes.ancho, cero),
        Paint()..color = colores.texto.withValues(alpha: 0.35)..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_PintorColumnas o) =>
      o.valores != valores || o.sel != sel || o.colores.serie != colores.serie || o.actual != actual;
}

// ---------------------------------------------------------------------------
// Línea (una serie)
// ---------------------------------------------------------------------------

/// Línea de 2 px con puntos en cada dato, lavado al 10 % y etiqueta en el
/// último punto. Hover/toque: cruz vertical + tooltip del punto más cercano.
class GraficaLinea extends StatefulWidget {
  const GraficaLinea({
    super.key,
    required this.puntos,
    required this.xMin,
    required this.xMax,
    required this.etiquetaX,
    required this.marcasX,
    required this.formatearValor,
    required this.tooltip,
    required this.descripcion,
    this.alto = 220,
  });

  final List<PuntoGrafica> puntos;
  final double xMin;
  final double xMax;

  /// Texto del eje X para una marca.
  final String Function(double x) etiquetaX;

  /// Posiciones del eje X donde poner etiqueta.
  final List<double> marcasX;
  final String Function(double) formatearValor;
  final List<String> Function(int i) tooltip;
  final String descripcion;
  final double alto;

  @override
  State<GraficaLinea> createState() => _GraficaLineaState();
}

class _GraficaLineaState extends State<GraficaLinea> {
  int? _sel;

  double _px(double x, double ancho) {
    final area = ancho - _Ejes.izquierda - _Ejes.derecha;
    final rango = widget.xMax - widget.xMin;
    return _Ejes.izquierda + (rango == 0 ? area / 2 : (x - widget.xMin) / rango * area);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.puntos;
    return _MarcoInteractivo(
      alto: widget.alto,
      descripcion: widget.descripcion,
      cantidad: p.length,
      seleccion: _sel,
      alSeleccionar: (i) => setState(() => _sel = i),
      indiceEn: (dx, ancho) {
        if (p.isEmpty) return null;
        var mejor = 0;
        for (var i = 1; i < p.length; i++) {
          if ((_px(p[i].x, ancho) - dx).abs() < (_px(p[mejor].x, ancho) - dx).abs()) mejor = i;
        }
        return mejor;
      },
      xDe: (i, ancho) => _px(p[i].x, ancho),
      tooltip: widget.tooltip,
      pintor: _PintorLinea(
        puntos: p,
        xMin: widget.xMin,
        xMax: widget.xMax,
        etiquetaX: widget.etiquetaX,
        marcasX: widget.marcasX,
        formatear: widget.formatearValor,
        sel: _sel,
        colores: ColoresGrafica.de(context),
        estiloTexto: Theme.of(context).textTheme.labelSmall!,
      ),
    );
  }
}

class _PintorLinea extends CustomPainter {
  _PintorLinea({
    required this.puntos,
    required this.xMin,
    required this.xMax,
    required this.etiquetaX,
    required this.marcasX,
    required this.formatear,
    required this.sel,
    required this.colores,
    required this.estiloTexto,
  });

  final List<PuntoGrafica> puntos;
  final double xMin;
  final double xMax;
  final String Function(double) etiquetaX;
  final List<double> marcasX;
  final String Function(double) formatear;
  final int? sel;
  final ColoresGrafica colores;
  final TextStyle estiloTexto;

  @override
  void paint(Canvas canvas, Size size) {
    if (puntos.isEmpty) return;
    final ys = puntos.map((p) => p.y);
    var minV = ys.reduce(math.min);
    var maxV = ys.reduce(math.max);
    final margen = math.max((maxV - minV) * 0.15, maxV.abs() * 0.02 + 0.5);
    minV -= margen;
    maxV += margen;
    final ejes = _Ejes(size, ticksBonitos(minV, maxV), colores, estiloTexto, formatear);
    ejes.pintarGrilla(canvas);

    final rango = xMax - xMin;
    double px(double x) => ejes.izq + (rango == 0 ? ejes.ancho / 2 : (x - xMin) / rango * ejes.ancho);

    // Etiquetas X
    for (final m in marcasX) {
      final tp = _texto(etiquetaX(m), estiloTexto.copyWith(color: colores.texto));
      final x = (px(m) - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(x, ejes.abajo + 6));
    }

    final pts = [for (final p in puntos) Offset(px(p.x), ejes.yDe(p.y))];

    // Lavado 10 % bajo la línea
    if (pts.length > 1) {
      final area = Path()..moveTo(pts.first.dx, ejes.abajo);
      for (final o in pts) {
        area.lineTo(o.dx, o.dy);
      }
      area
        ..lineTo(pts.last.dx, ejes.abajo)
        ..close();
      canvas.drawPath(area, Paint()..color = colores.serie.withValues(alpha: 0.10));

      final linea = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        linea.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        linea,
        Paint()
          ..color = colores.serie
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    // Cruz vertical de la selección
    if (sel != null) {
      canvas.drawLine(Offset(pts[sel!].dx, ejes.arriba), Offset(pts[sel!].dx, ejes.abajo),
          Paint()..color = colores.texto.withValues(alpha: 0.4)..strokeWidth = 1);
    }

    // Puntos con anillo de superficie (2 px)
    for (var i = 0; i < pts.length; i++) {
      final radio = i == sel || i == pts.length - 1 ? 5.0 : 4.0;
      canvas.drawCircle(pts[i], radio + 2, Paint()..color = colores.superficie);
      canvas.drawCircle(pts[i], radio, Paint()..color = colores.serie);
    }

    // Etiqueta del último punto (encima, dentro del área)
    final ultimo = pts.last;
    final tp = _texto(formatear(puntos.last.y),
        estiloTexto.copyWith(color: colores.texto, fontWeight: FontWeight.w600));
    final lx = (ultimo.dx - tp.width / 2).clamp(ejes.izq, size.width - tp.width);
    tp.paint(canvas, Offset(lx, ultimo.dy - tp.height - 9));
  }

  @override
  bool shouldRepaint(_PintorLinea o) => o.puntos != puntos || o.sel != sel || o.colores.serie != colores.serie;
}

// ---------------------------------------------------------------------------
// Infraestructura común
// ---------------------------------------------------------------------------

/// Ejes, grilla y escala Y compartidos.
class _Ejes {
  _Ejes(this.size, this.ticks, this.colores, this.estilo, this.formatear);

  static const izquierda = 48.0;
  static const derecha = 12.0;
  static const superior = 22.0;
  static const inferior = 26.0;

  final Size size;
  final List<double> ticks;
  final ColoresGrafica colores;
  final TextStyle estilo;
  final String Function(double) formatear;

  double get izq => izquierda;
  double get ancho => size.width - izquierda - derecha;
  double get arriba => superior;
  double get abajo => size.height - inferior;

  double yDe(double v) {
    final lo = ticks.first;
    final hi = ticks.last;
    return abajo - (v - lo) / (hi - lo) * (abajo - arriba);
  }

  void pintarGrilla(Canvas canvas) {
    final linea = Paint()
      ..color = colores.grilla
      ..strokeWidth = 1;
    for (final t in ticks) {
      final y = yDe(t);
      canvas.drawLine(Offset(izq, y), Offset(izq + ancho, y), linea);
      final tp = _texto(formatear(t), estilo.copyWith(
        color: colores.texto,
        fontFeatures: const [FontFeature.tabularFigures()],
      ));
      tp.paint(canvas, Offset(izq - tp.width - 8, y - tp.height / 2));
    }
  }

  /// Etiquetas X para columnas por índice; se saltan si no caben.
  void pintarEtiquetasX(Canvas canvas, List<String> etiquetas) {
    if (etiquetas.isEmpty) return;
    final slot = ancho / etiquetas.length;
    final muestra = _texto(etiquetas.reduce((a, b) => a.length >= b.length ? a : b), estilo);
    final cada = math.max(1, ((muestra.width + 10) / slot).ceil());
    for (var i = etiquetas.length - 1; i >= 0; i -= cada) {
      final tp = _texto(etiquetas[i], estilo.copyWith(color: colores.texto));
      final cx = izq + slot * (i + 0.5);
      tp.paint(canvas, Offset(cx - tp.width / 2, abajo + 6));
    }
  }
}

TextPainter _texto(String s, TextStyle estilo) =>
    TextPainter(text: TextSpan(text: s, style: estilo), textDirection: TextDirection.ltr)..layout();

/// Marcas "bonitas" del eje Y (1, 2, 5 × 10ⁿ) que cubren [min, max].
List<double> ticksBonitos(double min, double max, {int objetivo = 4}) {
  if (max <= min) max = min + 1;
  final bruto = (max - min) / objetivo;
  final magnitud = math.pow(10, (math.log(bruto) / math.ln10).floor()).toDouble();
  final norm = bruto / magnitud;
  final paso = (norm < 1.5 ? 1 : norm < 3 ? 2 : norm < 7 ? 5 : 10) * magnitud;
  final inicio = (min / paso).floor() * paso;
  final fin = (max / paso).ceil() * paso;
  return [for (var v = inicio; v <= fin + paso / 2; v += paso) double.parse(v.toStringAsFixed(6))];
}

/// Hover, toque y teclado (← →) + tooltip posicionado. Lo comparten ambas gráficas.
class _MarcoInteractivo extends StatefulWidget {
  const _MarcoInteractivo({
    required this.alto,
    required this.descripcion,
    required this.cantidad,
    required this.seleccion,
    required this.alSeleccionar,
    required this.indiceEn,
    required this.xDe,
    required this.tooltip,
    required this.pintor,
  });

  final double alto;
  final String descripcion;
  final int cantidad;
  final int? seleccion;
  final ValueChanged<int?> alSeleccionar;
  final int? Function(double dx, double ancho) indiceEn;
  final double Function(int i, double ancho) xDe;
  final List<String>? Function(int i) tooltip;
  final CustomPainter pintor;

  @override
  State<_MarcoInteractivo> createState() => _MarcoInteractivoState();
}

class _MarcoInteractivoState extends State<_MarcoInteractivo> {
  bool _foco = false;

  KeyEventResult _tecla(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || widget.cantidad == 0) return KeyEventResult.ignored;
    final actual = widget.seleccion ?? widget.cantidad;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      widget.alSeleccionar((actual - 1).clamp(0, widget.cantidad - 1));
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
      widget.alSeleccionar((actual + 1).clamp(0, widget.cantidad - 1));
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      widget.alSeleccionar(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.descripcion,
      child: Focus(
        onKeyEvent: _tecla,
        onFocusChange: (f) => setState(() => _foco = f),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
            border: Border.all(color: _foco ? esquema.primary : Colors.transparent, width: 1.5),
          ),
          child: SizedBox(
            height: widget.alto,
            child: LayoutBuilder(
              builder: (context, c) {
                final ancho = c.maxWidth;
                void elegir(Offset p) => widget.alSeleccionar(widget.indiceEn(p.dx, ancho));
                final sel = widget.seleccion;
                final lineas = sel == null ? null : widget.tooltip(sel);
                return MouseRegion(
                  onHover: (e) => elegir(e.localPosition),
                  onExit: (_) => widget.alSeleccionar(null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => elegir(d.localPosition),
                    onHorizontalDragUpdate: (d) => elegir(d.localPosition),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(child: CustomPaint(painter: widget.pintor)),
                        if (sel != null && lineas != null)
                          _Tooltip(lineas: lineas, x: widget.xDe(sel, ancho), ancho: ancho),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Tooltip extends StatelessWidget {
  const _Tooltip({required this.lineas, required this.x, required this.ancho});

  final List<String> lineas;
  final double x;
  final double ancho;

  static const _anchoCaja = 176.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    // Al costado de la marca (no encima), para no taparla; a la izquierda si no cabe.
    const separacion = 16.0;
    final aLaDerecha = x + separacion + _anchoCaja <= ancho;
    final izquierda = (aLaDerecha ? x + separacion : x - separacion - _anchoCaja)
        .clamp(0.0, math.max(0.0, ancho - _anchoCaja))
        .toDouble();
    return Positioned(
      left: izquierda,
      top: 0,
      width: _anchoCaja,
      child: IgnorePointer(
        child: Material(
          elevation: 3,
          color: esquema.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(lineas.first, style: t.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
                for (final l in lineas.skip(1)) Text(l, style: t.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
