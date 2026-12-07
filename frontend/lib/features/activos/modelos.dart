/// Modelos de activos y alquileres (espejo de ActivosDtos del backend).
library;

import 'package:flutter/material.dart';

import '../../ui/componentes.dart';
import '../finanzas/modelos.dart' show GastosImputados;

enum TipoActivo {
  tractor('TRACTOR', 'Tractor', Icons.agriculture_outlined),
  implemento('IMPLEMENTO', 'Implemento', Icons.handyman_outlined),
  vehiculo('VEHICULO', 'Vehículo', Icons.local_shipping_outlined),
  moto('MOTO', 'Moto', Icons.two_wheeler_outlined),
  bomba('BOMBA', 'Bomba de agua', Icons.water_outlined),
  plantaElectrica('PLANTA_ELECTRICA', 'Planta eléctrica', Icons.bolt_outlined),
  ordenadora('ORDENADORA', 'Ordeñadora', Icons.water_drop_outlined),
  equipo('EQUIPO', 'Equipo', Icons.precision_manufacturing_outlined),
  instalacion('INSTALACION', 'Instalación', Icons.warehouse_outlined),
  otro('OTRO', 'Otro', Icons.category_outlined);

  const TipoActivo(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static TipoActivo desde(String c) => values.firstWhere((x) => x.codigo == c, orElse: () => otro);
}

enum Medidor {
  horas('HORAS', 'Horómetro', 'h'),
  km('KM', 'Odómetro', 'km'),
  ninguno('NINGUNO', 'Sin medidor', '');

  const Medidor(this.codigo, this.etiqueta, this.unidad);
  final String codigo;
  final String etiqueta;
  final String unidad;

  static Medidor desde(String c) => values.firstWhere((x) => x.codigo == c, orElse: () => ninguno);
}

enum EstadoActivo {
  operativo('OPERATIVO', 'Operativo'),
  enReparacion('EN_REPARACION', 'En reparación'),
  baja('BAJA', 'Dado de baja');

  const EstadoActivo(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoActivo desde(String c) => values.firstWhere((x) => x.codigo == c);
}

enum EstadoServicio {
  alDia('AL_DIA', 'Servicio al día'),
  pronto('PRONTO', 'Servicio pronto'),
  vencido('VENCIDO', 'Servicio vencido'),
  sinPlan('SIN_PLAN', 'Sin plan de servicio');

  const EstadoServicio(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoServicio desde(String c) => values.firstWhere((x) => x.codigo == c);
}

enum TipoRegistro {
  uso('USO', 'Uso', Icons.timer_outlined),
  combustible('COMBUSTIBLE', 'Combustible', Icons.local_gas_station_outlined),
  mantenimiento('MANTENIMIENTO', 'Servicio', Icons.build_outlined),
  falla('FALLA', 'Falla', Icons.report_problem_outlined),
  reparacion('REPARACION', 'Reparación', Icons.handyman_outlined),
  traslado('TRASLADO', 'Traslado', Icons.local_shipping_outlined);

  const TipoRegistro(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static TipoRegistro desde(String c) => values.firstWhere((x) => x.codigo == c);

  /// Lo que se carga en la bitácora (el traslado tiene su propia acción).
  bool get usuario => this != traslado;
}

double? _num(Object? v) => (v as num?)?.toDouble();
DateTime? _fecha(Object? v) => v == null ? null : DateTime.parse(v as String);

/// "1.234,5 h"
String lecturaTexto(double v, Medidor m) => '${formatearNumero(v)} ${m.unidad}'.trim();

class Activo {
  Activo.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        tipo = TipoActivo.desde(j['tipo'] as String),
        marca = j['marca'] as String?,
        modelo = j['modelo'] as String?,
        serial = j['serial'] as String?,
        anio = (j['anio'] as num?)?.toInt(),
        fechaAdquisicion = _fecha(j['fechaAdquisicion']),
        valorUsd = _num(j['valorUsd']),
        medidor = Medidor.desde(j['medidor'] as String),
        lecturaInicial = _num(j['lecturaInicial']) ?? 0,
        servicioCada = _num(j['servicioCada']),
        servicioCadaDias = (j['servicioCadaDias'] as num?)?.toInt(),
        activo = j['activo'] as bool,
        observacion = j['observacion'] as String?,
        estado = EstadoActivo.desde(j['estado'] as String),
        fallaDesde = _fecha(j['fallaDesde']),
        falla = j['falla'] as String?,
        lecturaActual = _num(j['lecturaActual']),
        ultimoServicio = _fecha(j['ultimoServicio']),
        proximoServicioLectura = _num(j['proximoServicioLectura']),
        proximoServicioFecha = _fecha(j['proximoServicioFecha']),
        servicio = EstadoServicio.desde(j['servicio'] as String),
        uso30 = _num(j['uso30']),
        litros30 = _num(j['litros30']) ?? 0,
        consumo = _num(j['consumo']),
        alquiladoA = j['alquiladoA'] as String?,
        alquiladoHasta = _fecha(j['alquiladoHasta']),
        vidaUtilAnios = (j['vidaUtilAnios'] as num?)?.toInt(),
        valorResidualUsd = _num(j['valorResidualUsd']),
        depreciacionAnualUsd = _num(j['depreciacionAnualUsd']),
        depreciacionAcumuladaUsd = _num(j['depreciacionAcumuladaUsd']),
        valorLibrosUsd = _num(j['valorLibrosUsd']),
        establecimientoId = j['establecimientoId'] as String?;

  final String id;
  final String nombre;
  final TipoActivo tipo;
  final String? marca;
  final String? modelo;
  final String? serial;
  final int? anio;
  final DateTime? fechaAdquisicion;
  final double? valorUsd;
  final Medidor medidor;
  final double lecturaInicial;
  final double? servicioCada;
  final int? servicioCadaDias;
  final bool activo;
  final String? observacion;
  final EstadoActivo estado;
  final DateTime? fallaDesde;
  final String? falla;
  final double? lecturaActual;
  final DateTime? ultimoServicio;
  final double? proximoServicioLectura;
  final DateTime? proximoServicioFecha;
  final EstadoServicio servicio;
  final double? uso30;
  final double litros30;
  final double? consumo;
  final String? alquiladoA;
  final DateTime? alquiladoHasta;
  final int? vidaUtilAnios;
  final double? valorResidualUsd;

  /// Depreciación lineal (null sin valor o sin vida útil).
  final double? depreciacionAnualUsd;
  final double? depreciacionAcumuladaUsd;
  final double? valorLibrosUsd;
  final String? establecimientoId;

  bool get conMedidor => medidor != Medidor.ninguno;

  /// "John Deere 5075E · 2019"
  String get detalle => [
        [?marca, ?modelo].join(' '),
        if (anio != null) '$anio',
        ?serial,
      ].where((s) => s.isNotEmpty).join(' · ');

  /// Lo que falta para el próximo servicio: "faltan 10 h" o "vence el 03/06/2027".
  String? get proximoServicioTexto {
    final partes = <String>[
      if (proximoServicioLectura != null && lecturaActual != null)
        proximoServicioLectura! > lecturaActual!
            ? 'faltan ${lecturaTexto(proximoServicioLectura! - lecturaActual!, medidor)}'
            : 'a las ${lecturaTexto(proximoServicioLectura!, medidor)}',
      if (proximoServicioFecha != null) 'el ${formatearFecha(proximoServicioFecha!)}',
    ];
    return partes.isEmpty ? null : partes.join(' o ');
  }
}

class PanelActivos {
  PanelActivos.desdeJson(Map<String, dynamic> j)
      : activos = [for (final a in j['activos'] as List<dynamic>) Activo.desdeJson(a as Map<String, dynamic>)],
        enReparacion = (j['enReparacion'] as num).toInt(),
        servicioVencido = (j['servicioVencido'] as num).toInt(),
        servicioPronto = (j['servicioPronto'] as num).toInt();

  final List<Activo> activos;
  final int enReparacion;
  final int servicioVencido;
  final int servicioPronto;
}

class RegistroActivo {
  RegistroActivo.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        tipo = TipoRegistro.desde(j['tipo'] as String),
        fecha = DateTime.parse(j['fecha'] as String),
        lectura = _num(j['lectura']),
        litros = _num(j['litros']),
        descripcion = j['descripcion'] as String?,
        anulado = j['anulado'] as bool,
        motivoAnulacion = j['motivoAnulacion'] as String?;

  final String id;
  final TipoRegistro tipo;
  final DateTime fecha;
  final double? lectura;
  final double? litros;
  final String? descripcion;
  final bool anulado;
  final String? motivoAnulacion;

  String resumen(Medidor m) => [
        if (litros != null) '${formatearNumero(litros!)} l',
        if (lectura != null) lecturaTexto(lectura!, m),
        ?descripcion,
      ].join(' · ');
}

class ActivoDetalle {
  ActivoDetalle.desdeJson(Map<String, dynamic> j)
      : activo = Activo.desdeJson(j['activo'] as Map<String, dynamic>),
        registros = [
          for (final r in j['registros'] as List<dynamic>) RegistroActivo.desdeJson(r as Map<String, dynamic>),
        ],
        alquileres = [
          for (final a in j['alquileres'] as List<dynamic>) Alquiler.desdeJson(a as Map<String, dynamic>),
        ],
        gastos = GastosImputados.desdeJsonONull(j['gastos']);

  final Activo activo;
  final List<RegistroActivo> registros;
  final List<Alquiler> alquileres;

  /// Lo imputado en finanzas; null si el usuario no gestiona.
  final GastosImputados? gastos;
}

// ---------------------------------------------------------------------------
// Alquileres
// ---------------------------------------------------------------------------

enum Sentido {
  dado('DADO', 'Doy en alquiler', 'Por cobrar'),
  tomado('TOMADO', 'Tomo en alquiler', 'Por pagar');

  const Sentido(this.codigo, this.etiqueta, this.saldo);
  final String codigo;
  final String etiqueta;
  final String saldo;

  static Sentido desde(String c) => values.firstWhere((x) => x.codigo == c);
}

enum ObjetoAlquiler {
  maquinaria('MAQUINARIA', 'Maquinaria', Icons.agriculture_outlined),
  potrero('POTRERO', 'Potrero', Icons.fence_rounded),
  pastaje('PASTAJE', 'Pastaje', Icons.grass_outlined),
  tierra('TIERRA', 'Tierra', Icons.landscape_outlined),
  instalacion('INSTALACION', 'Instalación', Icons.warehouse_outlined),
  otro('OTRO', 'Otro', Icons.category_outlined);

  const ObjetoAlquiler(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static ObjetoAlquiler desde(String c) => values.firstWhere((x) => x.codigo == c, orElse: () => otro);
}

enum Modalidad {
  dia('DIA', 'Por día', 'día'),
  mes('MES', 'Por mes', 'mes'),
  hora('HORA', 'Por hora', 'hora'),
  hectarea('HECTAREA', 'Por hectárea', 'ha'),
  fijo('FIJO', 'Monto fijo', '');

  const Modalidad(this.codigo, this.etiqueta, this.unidad);
  final String codigo;
  final String etiqueta;
  final String unidad;

  /// HORA y HECTAREA se cobran según el trabajo cargado.
  bool get porTrabajo => this == hora || this == hectarea;
  bool get periodica => this == dia || this == mes;

  static Modalidad desde(String c) => values.firstWhere((x) => x.codigo == c);
}

enum EstadoAlquiler {
  vigente('VIGENTE', 'Vigente'),
  programado('PROGRAMADO', 'Programado'),
  terminado('TERMINADO', 'Terminado'),
  anulado('ANULADO', 'Anulado');

  const EstadoAlquiler(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;

  static EstadoAlquiler desde(String c) => values.firstWhere((x) => x.codigo == c);
}

class Alquiler {
  Alquiler.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        sentido = Sentido.desde(j['sentido'] as String),
        objeto = ObjetoAlquiler.desde(j['objeto'] as String),
        activoId = j['activoId'] as String?,
        potreroId = j['potreroId'] as String?,
        bien = j['bien'] as String?,
        contraparte = j['contraparte'] as String,
        descripcion = j['descripcion'] as String,
        modalidad = Modalidad.desde(j['modalidad'] as String),
        tarifaUsd = _num(j['tarifaUsd'])!,
        cantidad = _num(j['cantidad']) ?? 1,
        inicio = DateTime.parse(j['inicio'] as String),
        fin = _fecha(j['fin']),
        observacion = j['observacion'] as String?,
        estado = EstadoAlquiler.desde(j['estado'] as String),
        motivoAnulacion = j['motivoAnulacion'] as String?,
        periodos = (j['periodos'] as num?)?.toInt(),
        devengadoUsd = _num(j['devengadoUsd'])!,
        pagadoUsd = _num(j['pagadoUsd'])!,
        saldoUsd = _num(j['saldoUsd'])!;

  final String id;
  final Sentido sentido;
  final ObjetoAlquiler objeto;
  final String? activoId;
  final String? potreroId;
  final String? bien;
  final String contraparte;
  final String descripcion;
  final Modalidad modalidad;
  final double tarifaUsd;
  final double cantidad;
  final DateTime inicio;
  final DateTime? fin;
  final String? observacion;
  final EstadoAlquiler estado;
  final String? motivoAnulacion;
  final int? periodos;
  final double devengadoUsd;
  final double pagadoUsd;
  final double saldoUsd;

  /// "USD 8,00 por mes × 50" · "USD 35,00 por hora"
  String get tarifaTexto {
    final base = 'USD ${formatearMonto(tarifaUsd)}';
    if (modalidad == Modalidad.fijo) return base;
    final porCantidad = cantidad != 1 && !modalidad.porTrabajo ? ' × ${formatearNumero(cantidad)}' : '';
    return '$base por ${modalidad.unidad}$porCantidad';
  }

  /// "del 01/10/2026 al 31/12/2026" o "desde el 01/10/2026"
  String get vigencia =>
      fin == null ? 'desde el ${formatearFecha(inicio)}' : 'del ${formatearFecha(inicio)} al ${formatearFecha(fin!)}';
}

class PanelAlquileres {
  PanelAlquileres.desdeJson(Map<String, dynamic> j)
      : alquileres = [for (final a in j['alquileres'] as List<dynamic>) Alquiler.desdeJson(a as Map<String, dynamic>)],
        porCobrarUsd = _num(j['porCobrarUsd'])!,
        porPagarUsd = _num(j['porPagarUsd'])!;

  final List<Alquiler> alquileres;
  final double porCobrarUsd;
  final double porPagarUsd;
}

class MovimientoAlquiler {
  MovimientoAlquiler.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        pago = j['tipo'] == 'PAGO',
        fecha = DateTime.parse(j['fecha'] as String),
        cantidad = _num(j['cantidad']),
        montoUsd = _num(j['montoUsd'])!,
        referencia = j['referencia'] as String?,
        observacion = j['observacion'] as String?,
        anulado = j['anulado'] as bool;

  final String id;
  final bool pago;
  final DateTime fecha;
  final double? cantidad;
  final double montoUsd;
  final String? referencia;
  final String? observacion;
  final bool anulado;
}

class AlquilerDetalle {
  AlquilerDetalle.desdeJson(Map<String, dynamic> j)
      : alquiler = Alquiler.desdeJson(j['alquiler'] as Map<String, dynamic>),
        movimientos = [
          for (final m in j['movimientos'] as List<dynamic>) MovimientoAlquiler.desdeJson(m as Map<String, dynamic>),
        ];

  final Alquiler alquiler;
  final List<MovimientoAlquiler> movimientos;
}
