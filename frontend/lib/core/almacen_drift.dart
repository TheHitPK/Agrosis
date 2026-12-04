import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

import 'offline.dart';

/// Almacén por plataforma: SQLite (Drift) en teléfono y escritorio; en web,
/// memoria (sin service worker la app web no abre sin señal de todos modos).
AlmacenLocal almacenPorDefecto() => kIsWeb ? AlmacenMemoria() : AlmacenDrift(BaseLocal(driftDatabase(name: 'agrosis')));

/// Base local sin generación de código: dos tablas con SQL a mano.
class BaseLocal extends GeneratedDatabase {
  BaseLocal(super.executor);

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await customStatement('''
            CREATE TABLE respuesta_cache (
              usuario TEXT NOT NULL,
              ruta TEXT NOT NULL,
              cuerpo TEXT NOT NULL,
              guardado_en INTEGER NOT NULL,
              PRIMARY KEY (usuario, ruta)
            )''');
          await customStatement('''
            CREATE TABLE pendiente (
              id TEXT PRIMARY KEY,
              usuario TEXT NOT NULL,
              ruta TEXT NOT NULL,
              cuerpo TEXT NOT NULL,
              descripcion TEXT NOT NULL,
              animal_id TEXT,
              creado_en INTEGER NOT NULL,
              error TEXT
            )''');
        },
      );
}

class AlmacenDrift implements AlmacenLocal {
  AlmacenDrift(this.db);

  final BaseLocal db;

  @override
  Future<({String cuerpo, DateTime guardadoEn})?> leerCache(String usuario, String ruta) async {
    final fila = await db.customSelect(
      'SELECT cuerpo, guardado_en FROM respuesta_cache WHERE usuario = ? AND ruta = ?',
      variables: [Variable.withString(usuario), Variable.withString(ruta)],
    ).getSingleOrNull();
    if (fila == null) return null;
    return (
      cuerpo: fila.read<String>('cuerpo'),
      guardadoEn: DateTime.fromMillisecondsSinceEpoch(fila.read<int>('guardado_en')),
    );
  }

  @override
  Future<void> guardarCache(String usuario, String ruta, String cuerpo) => db.customStatement(
        'INSERT OR REPLACE INTO respuesta_cache (usuario, ruta, cuerpo, guardado_en) VALUES (?, ?, ?, ?)',
        [usuario, ruta, cuerpo, DateTime.now().millisecondsSinceEpoch],
      );

  @override
  Future<void> borrarCache(String usuario) =>
      db.customStatement('DELETE FROM respuesta_cache WHERE usuario = ?', [usuario]);

  @override
  Future<void> encolar(Pendiente p) => db.customStatement(
        'INSERT OR REPLACE INTO pendiente (id, usuario, ruta, cuerpo, descripcion, animal_id, creado_en, error) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, NULL)',
        [p.id, p.usuario, p.ruta, jsonEncode(p.cuerpo), p.descripcion, p.animalId, p.creadoEn.millisecondsSinceEpoch],
      );

  @override
  Future<List<Pendiente>> pendientes(String usuario) async {
    final filas = await db.customSelect(
      'SELECT * FROM pendiente WHERE usuario = ? ORDER BY creado_en',
      variables: [Variable.withString(usuario)],
    ).get();
    return [
      for (final f in filas)
        Pendiente(
          id: f.read<String>('id'),
          usuario: f.read<String>('usuario'),
          ruta: f.read<String>('ruta'),
          cuerpo: jsonDecode(f.read<String>('cuerpo')) as Map<String, dynamic>,
          descripcion: f.read<String>('descripcion'),
          animalId: f.readNullable<String>('animal_id'),
          creadoEn: DateTime.fromMillisecondsSinceEpoch(f.read<int>('creado_en')),
          error: f.readNullable<String>('error'),
        ),
    ];
  }

  @override
  Future<void> quitar(String id) => db.customStatement('DELETE FROM pendiente WHERE id = ?', [id]);

  @override
  Future<void> rechazar(String id, String error) =>
      db.customStatement('UPDATE pendiente SET error = ? WHERE id = ?', [error, id]);
}
