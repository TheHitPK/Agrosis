/// Modelos del módulo producción (espejo de ProduccionDtos del backend).
library;

import 'package:flutter/material.dart';

enum Sexo {
  m('M', 'Macho', Icons.male_rounded),
  h('H', 'Hembra', Icons.female_rounded);

  const Sexo(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static Sexo desde(String c) => Sexo.values.firstWhere((s) => s.codigo == c);
}

enum Origen {
  nacimiento('NACIMIENTO', 'Nacido en la finca'),
  compra('COMPRA', 'Comprado'),
  inventarioInicial('INVENTARIO_INICIAL', 'Inventario inicial');

  const Origen(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static Origen desde(String c) => Origen.values.firstWhere((o) => o.codigo == c);
}

enum EstadoAnimal {
  activo('ACTIVO', 'Activo'),
  vendido('VENDIDO', 'Vendido'),
  muerto('MUERTO', 'Muerto');

  const EstadoAnimal(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoAnimal desde(String c) => EstadoAnimal.values.firstWhere((e) => e.codigo == c);
}

enum EstadoReproductivo {
  vacia('VACIA', 'Vacía'),
  servida('SERVIDA', 'Servida'),
  prenada('PRENADA', 'Preñada');

  const EstadoReproductivo(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoReproductivo? desde(String? c) =>
      c == null ? null : EstadoReproductivo.values.firstWhere((e) => e.codigo == c);
}

enum PropositoRodeo {
  cria('CRIA', 'Cría'),
  levante('LEVANTE', 'Levante'),
  ceba('CEBA', 'Ceba'),
  lecheria('LECHERIA', 'Lechería'),
  dobleProposito('DOBLE_PROPOSITO', 'Doble propósito'),
  reproductores('REPRODUCTORES', 'Reproductores');

  const PropositoRodeo(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static PropositoRodeo desde(String c) => PropositoRodeo.values.firstWhere((p) => p.codigo == c);
}

/// Tipos de evento. [usuario] = el usuario puede registrarlo desde la ficha.
enum TipoEvento {
  nacimiento('NACIMIENTO', 'Nacimiento', Icons.child_friendly_outlined, usuario: false),
  ingreso('INGRESO', 'Ingreso', Icons.login_rounded, usuario: false),
  pesada('PESADA', 'Pesada', Icons.monitor_weight_outlined),
  servicio('SERVICIO', 'Servicio', Icons.favorite_border_rounded, soloHembras: true),
  diagnosticoPrenez('DIAGNOSTICO_PRENEZ', 'Diagnóstico de preñez', Icons.medical_services_outlined, soloHembras: true),
  parto('PARTO', 'Parto', Icons.pets_outlined, soloHembras: true),
  destete('DESTETE', 'Destete', Icons.call_split_rounded),
  cambioRodeo('CAMBIO_RODEO', 'Cambio de rodeo', Icons.swap_horiz_rounded),
  observacion('OBSERVACION', 'Observación', Icons.notes_rounded),
  venta('VENTA', 'Venta', Icons.sell_outlined),
  muerte('MUERTE', 'Muerte', Icons.do_not_disturb_on_outlined),
  anulacion('ANULACION', 'Anulación', Icons.undo_rounded, usuario: false),
  revision('REVISION', 'Revisión veterinaria', Icons.health_and_safety_outlined),
  // Aplicaciones de productos: se registran desde "Aplicar medicamento" (necesitan el botiquín).
  vacunacion('VACUNACION', 'Vacunación', Icons.vaccines_outlined, usuario: false),
  desparasitacion('DESPARASITACION', 'Desparasitación', Icons.bug_report_outlined, usuario: false),
  tratamiento('TRATAMIENTO', 'Tratamiento', Icons.medication_outlined, usuario: false),
  // Se registra desde "Trasladar a otra finca" (elige la finca, el rodeo y la guía).
  traslado('TRASLADO', 'Traslado a otra finca', Icons.local_shipping_outlined, usuario: false),
  // Solo cerdas: los lechones pasan a un lote o se venden al destete.
  desteteCamada('DESTETE_CAMADA', 'Destete de la camada', Icons.call_split_rounded, soloHembras: true);

  const TipoEvento(this.codigo, this.etiqueta, this.icono, {this.soloHembras = false, this.usuario = true});
  final String codigo;
  final String etiqueta;
  final IconData icono;
  final bool soloHembras;
  final bool usuario;

  /// Dar de baja al animal (se pide confirmación).
  bool get esBaja => this == venta || this == muerte;

  bool get aplicaProducto => this == vacunacion || this == desparasitacion || this == tratamiento;

  static TipoEvento desde(String c) => TipoEvento.values.firstWhere((t) => t.codigo == c);
}

class Raza {
  const Raza(this.id, this.nombre);
  factory Raza.desdeJson(Map<String, dynamic> j) => Raza(j['id'] as int, j['nombre'] as String);
  final int id;
  final String nombre;
}

class Rodeo {
  const Rodeo(this.id, this.nombre, this.proposito);
  factory Rodeo.desdeJson(Map<String, dynamic> j) =>
      Rodeo(j['id'] as String, j['nombre'] as String, PropositoRodeo.desde(j['proposito'] as String));
  final String id;
  final String nombre;
  final PropositoRodeo proposito;
}

class AnimalRef {
  const AnimalRef(this.id, this.identificacion, this.nombre);
  factory AnimalRef.desdeJson(Map<String, dynamic> j) =>
      AnimalRef(j['id'] as String, j['identificacion'] as String, j['nombre'] as String?);
  final String id;
  final String identificacion;
  final String? nombre;

  String get titulo => nombre == null ? identificacion : '$identificacion · $nombre';
}

class Animal {
  const Animal({
    required this.id,
    required this.identificacion,
    required this.sexo,
    required this.estado,
    this.nombre,
    this.raza,
    this.categoria,
    this.edadMeses,
    this.rodeo,
    this.pesoActualKg,
    this.fechaUltimoPeso,
    this.estadoReproductivo,
    this.retiroCarneHasta,
    this.condicionCorporal,
    this.fotoId,
    this.establecimientoId,
    this.especieId,
  });

  factory Animal.desdeJson(Map<String, dynamic> j) => Animal(
        id: j['id'] as String,
        identificacion: j['identificacion'] as String,
        nombre: j['nombre'] as String?,
        sexo: Sexo.desde(j['sexo'] as String),
        raza: j['raza'] == null ? null : Raza.desdeJson(j['raza'] as Map<String, dynamic>),
        categoria: j['categoriaEtiqueta'] as String?,
        edadMeses: j['edadMeses'] as int?,
        rodeo: j['rodeo'] == null ? null : Rodeo.desdeJson(j['rodeo'] as Map<String, dynamic>),
        estado: EstadoAnimal.desde(j['estado'] as String),
        pesoActualKg: (j['pesoActualKg'] as num?)?.toDouble(),
        fechaUltimoPeso: _fecha(j['fechaUltimoPeso']),
        estadoReproductivo: EstadoReproductivo.desde(j['estadoReproductivo'] as String?),
        retiroCarneHasta: _fecha(j['retiroCarneHasta']),
        condicionCorporal: (j['condicionCorporal'] as num?)?.toDouble(),
        fotoId: j['fotoId'] as String?,
        establecimientoId: j['establecimientoId'] as String?,
        especieId: j['especieId'] as int?,
      );

  /// 1 = bovino (el peso por foto solo aplica a bovinos).
  final int? especieId;

  bool get esBovino => especieId == null || especieId == 1;

  /// Finca del animal (para abrir la ficha desde el lector de QR).
  final String? establecimientoId;

  final String id;
  final String identificacion;
  final String? nombre;
  final Sexo sexo;
  final Raza? raza;
  final String? categoria;
  final int? edadMeses;
  final Rodeo? rodeo;
  final EstadoAnimal estado;
  final double? pesoActualKg;
  final DateTime? fechaUltimoPeso;
  final EstadoReproductivo? estadoReproductivo;

  /// No null = en retiro de carne hoy (no se puede vender para consumo).
  final DateTime? retiroCarneHasta;
  final double? condicionCorporal;

  /// Foto con el arete (se descarga de /api/archivos/{fotoId}).
  final String? fotoId;

  String get titulo => nombre == null ? identificacion : '$identificacion · $nombre';
}

enum Apetito {
  normal('NORMAL', 'Come normal'),
  bajo('BAJO', 'Come poco'),
  noCome('NO_COME', 'No come');

  const Apetito(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static Apetito? desde(String? c) => c == null ? null : Apetito.values.firstWhere((a) => a.codigo == c);
}

class ProximaDosis {
  ProximaDosis.desdeJson(Map<String, dynamic> j)
      : producto = j['producto'] as String,
        tipo = TipoEvento.desde(j['tipo'] as String),
        fecha = DateTime.parse(j['fecha'] as String),
        vencida = j['vencida'] as bool;

  final String producto;
  final TipoEvento tipo;
  final DateTime fecha;
  final bool vencida;
}

class Salud {
  Salud.desdeJson(Map<String, dynamic> j)
      : retiroCarneHasta = _fecha(j['retiroCarneHasta']),
        retiroLecheHasta = _fecha(j['retiroLecheHasta']),
        condicionCorporal = (j['condicionCorporal'] as num?)?.toDouble(),
        apetito = Apetito.desde(j['apetito'] as String?),
        fechaUltimaRevision = _fecha(j['fechaUltimaRevision']),
        proximasDosis = [
          for (final p in j['proximasDosis'] as List<dynamic>) ProximaDosis.desdeJson(p as Map<String, dynamic>)
        ];

  final DateTime? retiroCarneHasta;
  final DateTime? retiroLecheHasta;
  final double? condicionCorporal;
  final Apetito? apetito;
  final DateTime? fechaUltimaRevision;
  final List<ProximaDosis> proximasDosis;
}

class ComoPadre {
  ComoPadre.desdeJson(Map<String, dynamic> j)
      : servicios = j['servicios'] as int,
        crias = j['crias'] as int,
        ultimasCrias = [
          for (final c in j['ultimasCrias'] as List<dynamic>) AnimalRef.desdeJson(c as Map<String, dynamic>)
        ];

  final int servicios;
  final int crias;
  final List<AnimalRef> ultimasCrias;
}

/// Ciclo reproductivo de una hembra; lo de camada e indicadores es de cerdas.
class Reproduccion {
  Reproduccion.desdeJson(Map<String, dynamic> j)
      : ultimoServicio = _fecha(j['ultimoServicio']),
        partoProbable = _fecha(j['partoProbable']),
        diasGestacion = j['diasGestacion'] as int?,
        celosServidos = j['celosServidos'] as int? ?? 0,
        camadaAlPie = j['camadaAlPie'] as int?,
        diasLactancia = j['diasLactancia'] as int?,
        diasDesdeDestete = j['diasDesdeDestete'] as int?,
        intervaloDesteteServicio = j['intervaloDesteteServicio'] as int?,
        partosRegistrados = j['partosRegistrados'] as int? ?? 0,
        intervaloPartosDias = j['intervaloPartosDias'] as int?,
        promedioNacidosTotales = (j['promedioNacidosTotales'] as num?)?.toDouble(),
        promedioNacidosVivos = (j['promedioNacidosVivos'] as num?)?.toDouble(),
        promedioDestetados = (j['promedioDestetados'] as num?)?.toDouble(),
        mortalidadLactanciaPct = (j['mortalidadLactanciaPct'] as num?)?.toDouble(),
        destetadosPorAnio = (j['destetadosPorAnio'] as num?)?.toDouble();

  final DateTime? ultimoServicio;
  final DateTime? partoProbable;
  final int? diasGestacion;
  final int celosServidos;
  final int? camadaAlPie;
  final int? diasLactancia;
  final int? diasDesdeDestete;
  final int? intervaloDesteteServicio;
  final int partosRegistrados;
  final int? intervaloPartosDias;
  final double? promedioNacidosTotales;
  final double? promedioNacidosVivos;
  final double? promedioDestetados;
  final double? mortalidadLactanciaPct;
  final double? destetadosPorAnio;

  bool get conIndicadores =>
      promedioNacidosVivos != null || promedioDestetados != null || intervaloPartosDias != null;
}

class Evento {
  const Evento({
    required this.id,
    required this.fecha,
    required this.tipo,
    required this.datos,
    required this.anulado,
    this.pesoKg,
    this.observacion,
  });

  factory Evento.desdeJson(Map<String, dynamic> j) => Evento(
        id: j['id'] as String,
        fecha: _fecha(j['fecha'])!,
        tipo: TipoEvento.desde(j['tipo'] as String),
        pesoKg: (j['pesoKg'] as num?)?.toDouble(),
        datos: (j['datos'] as Map<String, dynamic>?) ?? const {},
        observacion: j['observacion'] as String?,
        anulado: j['anulado'] as bool? ?? false,
      );

  final String id;
  final DateTime fecha;
  final TipoEvento tipo;
  final double? pesoKg;
  final Map<String, dynamic> datos;
  final String? observacion;
  final bool anulado;
}

class AnimalDetalle {
  const AnimalDetalle({
    required this.animal,
    required this.origen,
    required this.crias,
    required this.numeroPartos,
    required this.destetado,
    required this.eventos,
    required this.salud,
    this.fechaNacimiento,
    this.madre,
    this.padre,
    this.fechaUltimoParto,
    this.fechaBaja,
    this.gdpKgDia,
    this.amamantando,
    this.diasAmamantando,
    this.comoPadre,
    this.reproduccion,
    this.qrUrl,
  });

  /// Ficha armada con el alta que todavía está en la cola (sin señal): datos
  /// del alta, sin historial (lo pendiente se muestra aparte). La reemplaza la
  /// del servidor cuando el alta se envía.
  factory AnimalDetalle.local(Map<String, dynamic> alta, {required String establecimientoId}) {
    final peso = alta['pesoKg'] as num?;
    return AnimalDetalle.desdeJson({
      'animal': {
        'id': alta['id'],
        'identificacion': alta['identificacion'],
        'nombre': alta['nombre'],
        'sexo': alta['sexo'],
        'estado': 'ACTIVO',
        'pesoActualKg': peso,
        'fechaUltimoPeso': peso == null ? null : alta['fechaIngreso'] ?? alta['fechaNacimiento'],
        'establecimientoId': establecimientoId,
        'especieId': alta['especieId'] ?? 1,
      },
      'origen': alta['origen'],
      'fechaNacimiento': alta['fechaNacimiento'],
      'salud': {'proximasDosis': <dynamic>[]},
      'crias': <dynamic>[],
      'numeroPartos': alta['partosPrevios'] ?? 0,
      'destetado': alta['origen'] != 'NACIMIENTO',
      'eventos': <dynamic>[],
    });
  }

  factory AnimalDetalle.desdeJson(Map<String, dynamic> j) => AnimalDetalle(
        animal: Animal.desdeJson(j['animal'] as Map<String, dynamic>),
        qrUrl: j['qrUrl'] as String?,
        fechaNacimiento: _fecha(j['fechaNacimiento']),
        origen: Origen.desde(j['origen'] as String),
        madre: j['madre'] == null ? null : AnimalRef.desdeJson(j['madre'] as Map<String, dynamic>),
        padre: j['padre'] == null ? null : AnimalRef.desdeJson(j['padre'] as Map<String, dynamic>),
        salud: Salud.desdeJson(j['salud'] as Map<String, dynamic>),
        amamantando: j['amamantando'] == null
            ? null
            : AnimalRef.desdeJson((j['amamantando'] as Map<String, dynamic>)['cria'] as Map<String, dynamic>),
        diasAmamantando: (j['amamantando'] as Map<String, dynamic>?)?['dias'] as int?,
        comoPadre: j['comoPadre'] == null ? null : ComoPadre.desdeJson(j['comoPadre'] as Map<String, dynamic>),
        reproduccion: j['reproduccion'] == null
            ? null
            : Reproduccion.desdeJson(j['reproduccion'] as Map<String, dynamic>),
        crias: [for (final c in j['crias'] as List<dynamic>) AnimalRef.desdeJson(c as Map<String, dynamic>)],
        numeroPartos: j['numeroPartos'] as int,
        fechaUltimoParto: _fecha(j['fechaUltimoParto']),
        destetado: j['destetado'] as bool,
        fechaBaja: _fecha(j['fechaBaja']),
        gdpKgDia: (j['gdpKgDia'] as num?)?.toDouble(),
        eventos: [for (final e in j['eventos'] as List<dynamic>) Evento.desdeJson(e as Map<String, dynamic>)],
      );

  final Animal animal;

  /// Lo que va impreso en el QR del arete.
  final String? qrUrl;
  final DateTime? fechaNacimiento;
  final Origen origen;
  final AnimalRef? madre;
  final AnimalRef? padre;
  final Salud salud;

  /// Cría al pie (hembra amamantando) y sus días de nacida.
  final AnimalRef? amamantando;
  final int? diasAmamantando;

  /// Solo machos: servicios y crías como padre.
  final ComoPadre? comoPadre;

  /// Solo hembras: parto probable, camada al pie e indicadores (cerdas).
  final Reproduccion? reproduccion;
  final List<AnimalRef> crias;
  final int numeroPartos;
  final DateTime? fechaUltimoParto;
  final bool destetado;
  final DateTime? fechaBaja;
  final double? gdpKgDia;
  final List<Evento> eventos;
}

DateTime? _fecha(Object? v) => v == null ? null : DateTime.parse(v as String);

/// Fecha de calendario (sin hora) para el backend: "2026-12-02".
String fechaIso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Instante para el backend: si la fecha elegida es hoy, usa la hora actual;
/// si es un día pasado, usa el mediodía local (evita saltos de día por zona horaria).
String instanteIso(DateTime dia) {
  final ahora = DateTime.now();
  final esHoy = dia.year == ahora.year && dia.month == ahora.month && dia.day == ahora.day;
  final valor = esHoy ? ahora : DateTime(dia.year, dia.month, dia.day, 12);
  return valor.toUtc().toIso8601String();
}
