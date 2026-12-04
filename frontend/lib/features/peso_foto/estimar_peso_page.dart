import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/uuid.dart';
import '../../ui/componentes.dart';
import '../../ui/tema.dart';
import '../../ui/vidrio.dart';
import '../produccion/modelos.dart';
import 'tarjeta_pdf.dart';

/// Resultado de POST /api/animales/{id}/peso-foto.
class EstimacionPeso {
  const EstimacionPeso({
    required this.id,
    required this.pesoKg,
    required this.pesoMinKg,
    required this.pesoMaxKg,
    required this.largoCm,
    required this.profundidadCm,
    required this.perimetroCm,
    required this.paresCalibracion,
    required this.avisos,
    this.vistaPrevia,
  });

  factory EstimacionPeso.desdeJson(Map<String, dynamic> j) {
    double n(String k) => (j[k] as num).toDouble();
    final vp = j['vistaPrevia'] as String?;
    Uint8List? imagen;
    if (vp != null && vp.isNotEmpty) {
      try {
        imagen = base64Decode(vp);
      } on FormatException {
        imagen = null;
      }
    }
    return EstimacionPeso(
      id: j['id'] as String,
      pesoKg: n('pesoKg'),
      pesoMinKg: n('pesoMinKg'),
      pesoMaxKg: n('pesoMaxKg'),
      largoCm: n('largoCm'),
      profundidadCm: n('profundidadCm'),
      perimetroCm: n('perimetroCm'),
      paresCalibracion: j['paresCalibracion'] as int,
      avisos: [for (final a in j['avisos'] as List<dynamic>) a as String],
      vistaPrevia: imagen,
    );
  }

  final String id;
  final double pesoKg;
  final double pesoMinKg;
  final double pesoMaxKg;
  final double largoCm;
  final double profundidadCm;
  final double perimetroCm;
  final int paresCalibracion;
  final List<String> avisos;
  final Uint8List? vistaPrevia;
}

/// Peso estimado con una foto de lado y la tarjeta de referencia.
/// Devuelve la ficha actualizada si se guardó el pesaje.
class EstimarPesoPage extends StatefulWidget {
  const EstimarPesoPage({super.key, required this.api, required this.animal, this.elegirFoto});

  final ApiClient api;
  final Animal animal;

  /// Para pruebas: reemplaza a la cámara/galería.
  final Future<(Uint8List, String)?> Function(ImageSource origen)? elegirFoto;

  @override
  State<EstimarPesoPage> createState() => _EstimarPesoPageState();
}

class _EstimarPesoPageState extends State<EstimarPesoPage> {
  EstimacionPeso? _estimacion;
  bool _midiendo = false;
  bool _guardando = false;
  String? _error;
  String? _errorPeso;
  final _peso = TextEditingController();

  @override
  void dispose() {
    _peso.dispose();
    super.dispose();
  }

  Future<(Uint8List, String)?> _pedirFoto(ImageSource origen) async {
    if (widget.elegirFoto != null) return widget.elegirFoto!(origen);
    // Más resolución que la foto de la ficha: la tarjeta puede verse pequeña si el animal está lejos.
    final archivo = await ImagePicker().pickImage(source: origen, maxWidth: 2400, maxHeight: 2400, imageQuality: 85);
    if (archivo == null) return null;
    return (await archivo.readAsBytes(), archivo.name);
  }

  Future<void> _foto(ImageSource origen) async {
    final (Uint8List, String)? foto;
    try {
      foto = await _pedirFoto(origen);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo abrir la cámara o la galería.');
      return;
    }
    if (foto == null || !mounted) return;
    setState(() {
      _midiendo = true;
      _error = null;
      _estimacion = null;
    });
    try {
      final j = await widget.api.subir('/api/animales/${widget.animal.id}/peso-foto', 'foto', foto.$1, foto.$2)
          as Map<String, dynamic>;
      final e = EstimacionPeso.desdeJson(j);
      if (!mounted) return;
      setState(() {
        _estimacion = e;
        _peso.text = formatearNumero(e.pesoKg, decimales: 0);
        _errorPeso = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _midiendo = false);
    }
  }

  Future<void> _guardar() async {
    final e = _estimacion!;
    final kg = leerNumero(_peso.text);
    if (kg == null || kg <= 0 || kg > 2000) {
      setState(() => _errorPeso = 'Escribe un peso válido en kg');
      return;
    }
    setState(() {
      _guardando = true;
      _errorPeso = null;
    });
    try {
      final j = await widget.api.post('/api/animales/${widget.animal.id}/eventos', {
        'id': uuidV4(),
        'tipo': 'PESADA',
        'pesoKg': kg,
        'datos': {'estimacionId': e.id},
      }) as Map<String, dynamic>;
      if (mounted) Navigator.pop(context, AnimalDetalle.desdeJson(j));
    } on ApiException catch (err) {
      if (mounted) setState(() => _errorPeso = err.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _imprimirTarjeta() async {
    try {
      await imprimirTarjeta();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No se pudo preparar la tarjeta para imprimir.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _estimacion;
    return PantallaHierbas(
      titulo: 'Peso por foto',
      subtitulo: widget.animal.titulo,
      acciones: [
        IconButton(
          tooltip: 'Imprimir tarjeta de referencia',
          icon: const Icon(Icons.print_outlined),
          onPressed: _imprimirTarjeta,
        ),
      ],
      cuerpo: ListView(
        padding: const EdgeInsets.fromLTRB(AgroEspacio.l, AgroEspacio.s, AgroEspacio.l, AgroEspacio.xl),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_midiendo)
                    const _Midiendo()
                  else if (e != null)
                    _Resultado(
                      estimacion: e,
                      peso: _peso,
                      errorPeso: _errorPeso,
                      guardando: _guardando,
                      alGuardar: _guardar,
                      alRepetir: () => _foto(ImageSource.camera),
                    )
                  else ...[
                    if (_error != null) ...[
                      PanelEstado(
                        icono: Icons.no_photography_outlined,
                        titulo: 'No se pudo medir',
                        texto: _error!,
                      ),
                      const SizedBox(height: AgroEspacio.m),
                    ],
                    _Instrucciones(
                      alTomar: () => _foto(ImageSource.camera),
                      alGaleria: () => _foto(ImageSource.gallery),
                      alImprimir: _imprimirTarjeta,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Instrucciones extends StatelessWidget {
  const _Instrucciones({required this.alTomar, required this.alGaleria, required this.alImprimir});

  final VoidCallback alTomar;
  final VoidCallback alGaleria;
  final VoidCallback alImprimir;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    Widget paso(IconData icono, String texto) => Padding(
          padding: const EdgeInsets.only(bottom: AgroEspacio.m),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icono, color: esquema.primary),
            const SizedBox(width: AgroEspacio.m),
            Expanded(child: Text(texto, style: t.bodyMedium)),
          ]),
        );

    return PanelVidrio(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Cómo tomar la foto', style: t.titleMedium),
          const SizedBox(height: AgroEspacio.m),
          paso(Icons.crop_landscape_outlined, 'De lado (de perfil), con el animal completo en la foto: '
              'de la cabeza a la cola y hasta las pezuñas.'),
          paso(Icons.accessibility_new_outlined, 'Parado derecho, en terreno plano, sin otro animal delante.'),
          paso(Icons.qr_code_2_outlined, 'La tarjeta de referencia plana contra su costado (o justo a su lado), '
              'mirando a la cámara y completa.'),
          paso(Icons.straighten_outlined, 'A 3 o 4 metros, con la cámara a la altura de la mitad del cuerpo.'),
          const SizedBox(height: AgroEspacio.s),
          FilledButton.icon(
            onPressed: alTomar,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Tomar foto'),
          ),
          const SizedBox(height: AgroEspacio.s),
          OutlinedButton.icon(
            onPressed: alGaleria,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Elegir de la galería'),
          ),
          const SizedBox(height: AgroEspacio.m),
          Text(
            '¿No tienes la tarjeta? Imprímela en tamaño real (cuadro negro de 18 cm).',
            style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: alImprimir,
              icon: const Icon(Icons.print_outlined),
              label: const Text('Imprimir tarjeta de referencia'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Midiendo extends StatelessWidget {
  const _Midiendo();

  @override
  Widget build(BuildContext context) {
    return const PanelVidrio(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AgroEspacio.l),
        child: Column(children: [
          CircularProgressIndicator(),
          SizedBox(height: AgroEspacio.m),
          Text('Midiendo el animal…'),
        ]),
      ),
    );
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({
    required this.estimacion,
    required this.peso,
    required this.errorPeso,
    required this.guardando,
    required this.alGuardar,
    required this.alRepetir,
  });

  final EstimacionPeso estimacion;
  final TextEditingController peso;
  final String? errorPeso;
  final bool guardando;
  final VoidCallback alGuardar;
  final VoidCallback alRepetir;

  @override
  Widget build(BuildContext context) {
    final e = estimacion;
    final t = Theme.of(context).textTheme;
    final esquema = Theme.of(context).colorScheme;
    String kg(double v) => '${formatearNumero(v, decimales: 0)} kg';
    String cm(double v) => '${formatearNumero(v, decimales: 0)} cm';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (e.vistaPrevia != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AgroEspacio.radioCampo),
            child: Image.memory(e.vistaPrevia!, fit: BoxFit.contain, gaplessPlayback: true,
                semanticLabel: 'Silueta medida del animal'),
          ),
          const SizedBox(height: AgroEspacio.xs),
          Text('En verde, lo que se midió; en amarillo, la tarjeta. Si la silueta no calza con el animal, '
              'toma otra foto.', style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant)),
          const SizedBox(height: AgroEspacio.m),
        ],
        PanelVidrio(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Peso estimado', style: t.labelMedium?.copyWith(color: esquema.onSurfaceVariant)),
              Text('≈ ${kg(e.pesoKg)}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600)),
              Text('Entre ${kg(e.pesoMinKg)} y ${kg(e.pesoMaxKg)}', style: t.bodyLarge),
              const SizedBox(height: AgroEspacio.m),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(e.paresCalibracion == 0 ? Icons.info_outline : Icons.verified_outlined,
                    size: 18, color: esquema.onSurfaceVariant),
                const SizedBox(width: AgroEspacio.s),
                Expanded(
                  child: Text(
                    e.paresCalibracion == 0
                        ? 'Sin calibrar todavía. Cuando peses animales en báscula el mismo día de su foto, '
                            'el sistema aprende y las próximas estimaciones salen más precisas.'
                        : 'Calibrado con ${e.paresCalibracion} '
                            '${e.paresCalibracion == 1 ? 'pesaje' : 'pesajes'} de báscula de tu ganado.',
                    style: t.bodySmall?.copyWith(color: esquema.onSurfaceVariant),
                  ),
                ),
              ]),
              for (final aviso in e.avisos) ...[
                const SizedBox(height: AgroEspacio.s),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: esquema.error),
                  const SizedBox(width: AgroEspacio.s),
                  Expanded(child: Text(aviso, style: t.bodySmall?.copyWith(color: esquema.error))),
                ]),
              ],
              const SizedBox(height: AgroEspacio.m),
              Wrap(spacing: AgroEspacio.xl, runSpacing: AgroEspacio.s, children: [
                _Medida('Largo del cuerpo', cm(e.largoCm)),
                _Medida('Profundidad', cm(e.profundidadCm)),
                _Medida('Perímetro del pecho', '≈ ${cm(e.perimetroCm)}'),
              ]),
            ],
          ),
        ),
        const SizedBox(height: AgroEspacio.m),
        PanelVidrio(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: peso,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Peso a registrar',
                  suffixText: 'kg',
                  helperText: 'Puedes corregirlo antes de guardar. Queda marcado como estimado por foto.',
                  errorText: errorPeso,
                ),
                onSubmitted: (_) => alGuardar(),
              ),
              const SizedBox(height: AgroEspacio.m),
              FilledButton.icon(
                onPressed: guardando ? null : alGuardar,
                icon: guardando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: const Text('Guardar pesaje'),
              ),
              const SizedBox(height: AgroEspacio.s),
              TextButton.icon(
                onPressed: guardando ? null : alRepetir,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Tomar otra foto'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Medida extends StatelessWidget {
  const _Medida(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(etiqueta, style: t.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      Text(valor, style: t.bodyLarge),
    ]);
  }
}
