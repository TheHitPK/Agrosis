/// Modelos de sanidad (espejo de SanidadDtos del backend).
library;

import 'package:flutter/material.dart';

import '../produccion/modelos.dart';

enum TipoProducto {
  vacuna('VACUNA', 'Vacuna', Icons.vaccines_outlined),
  antiparasitario('ANTIPARASITARIO', 'Antiparasitario', Icons.bug_report_outlined),
  antibiotico('ANTIBIOTICO', 'Antibiótico', Icons.medication_outlined),
  antiinflamatorio('ANTIINFLAMATORIO', 'Antiinflamatorio', Icons.healing_outlined),
  vitamina('VITAMINA', 'Vitamina / mineral', Icons.local_florist_outlined),
  hormona('HORMONA', 'Hormona', Icons.science_outlined),
  otro('OTRO', 'Otro', Icons.medical_services_outlined);

  const TipoProducto(this.codigo, this.etiqueta, this.icono);
  final String codigo;
  final String etiqueta;
  final IconData icono;

  static TipoProducto desde(String c) => TipoProducto.values.firstWhere((t) => t.codigo == c);

  /// Tipo de evento que corresponde por defecto a este producto.
  TipoEvento get eventoSugerido => switch (this) {
        TipoProducto.vacuna => TipoEvento.vacunacion,
        TipoProducto.antiparasitario => TipoEvento.desparasitacion,
        _ => TipoEvento.tratamiento,
      };
}

enum Via {
  subcutanea('SUBCUTANEA', 'Subcutánea'),
  intramuscular('INTRAMUSCULAR', 'Intramuscular'),
  intravenosa('INTRAVENOSA', 'Intravenosa'),
  oral('ORAL', 'Oral'),
  pourOn('POUR_ON', 'Pour-on (dorsal)'),
  intramamaria('INTRAMAMARIA', 'Intramamaria'),
  otra('OTRA', 'Otra');

  const Via(this.codigo, this.etiqueta);
  final String codigo;
  final String etiqueta;
}

class Producto {
  Producto.desdeJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        tipo = TipoProducto.desde(j['tipo'] as String),
        principioActivo = j['principioActivo'] as String?,
        unidad = j['unidad'] as String,
        retiroCarneDias = j['retiroCarneDias'] as int,
        retiroLecheDias = j['retiroLecheDias'] as int,
        retiroHuevoDias = j['retiroHuevoDias'] as int? ?? 0,
        costoUnidadUsd = (j['costoUnidadUsd'] as num?)?.toDouble();

  final String id;
  final String nombre;
  final TipoProducto tipo;
  final String? principioActivo;
  final String unidad;
  final int retiroCarneDias;
  final int retiroLecheDias;
  final int retiroHuevoDias;
  final double? costoUnidadUsd;

  String get retiroTexto {
    if (retiroCarneDias == 0 && retiroLecheDias == 0 && retiroHuevoDias == 0) return 'Sin retiro';
    return [
      if (retiroCarneDias > 0) 'carne $retiroCarneDias d',
      if (retiroLecheDias > 0) 'leche $retiroLecheDias d',
      if (retiroHuevoDias > 0) 'huevo $retiroHuevoDias d',
    ].join(' · ');
  }
}

class DosisPendiente {
  DosisPendiente.desdeJson(Map<String, dynamic> j)
      : animal = AnimalRef.desdeJson(j['animal'] as Map<String, dynamic>),
        producto = j['producto'] as String,
        tipo = TipoEvento.desde(j['tipo'] as String),
        fecha = DateTime.parse(j['fecha'] as String),
        vencida = j['vencida'] as bool;

  final AnimalRef animal;
  final String producto;
  final TipoEvento tipo;
  final DateTime fecha;
  final bool vencida;
}

class EnRetiro {
  EnRetiro.desdeJson(Map<String, dynamic> j)
      : animal = AnimalRef.desdeJson(j['animal'] as Map<String, dynamic>),
        carneHasta = j['carneHasta'] == null ? null : DateTime.parse(j['carneHasta'] as String),
        lecheHasta = j['lecheHasta'] == null ? null : DateTime.parse(j['lecheHasta'] as String);

  final AnimalRef animal;
  final DateTime? carneHasta;
  final DateTime? lecheHasta;
}

class Agenda {
  Agenda.desdeJson(Map<String, dynamic> j)
      : dosis = [for (final d in j['dosis'] as List<dynamic>) DosisPendiente.desdeJson(d as Map<String, dynamic>)],
        enRetiro = [for (final r in j['enRetiro'] as List<dynamic>) EnRetiro.desdeJson(r as Map<String, dynamic>)];

  final List<DosisPendiente> dosis;
  final List<EnRetiro> enRetiro;
}
