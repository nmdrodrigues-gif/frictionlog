import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import '../models/turno.dart';
import '../models/pedido.dart';
import '../models/evento.dart';
import '../models/gps_point.dart';
import '../models/nota.dart';
import '../models/fotografia.dart';

/// Singleton SQLite database helper.
/// All tables are created here; methods cover full CRUD needed by the app.
class DatabaseHelper {
  static const _dbName = 'frictionlog.db';
  static const _dbVersion = 1;

  // Singleton
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _dbName);
    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onConfigure: (db) async => await db.execute('PRAGMA foreign_keys = ON'),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // Turnos (shifts)
    await db.execute('''
      CREATE TABLE turnos (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        estafeta_id TEXT    NOT NULL,
        plataforma  TEXT    NOT NULL,
        observacoes TEXT,
        inicio      TEXT    NOT NULL,
        fim         TEXT
      )
    ''');

    // Pedidos (orders)
    await db.execute('''
      CREATE TABLE pedidos (
        id        INTEGER PRIMARY KEY AUTOINCREMENT,
        turno_id  INTEGER NOT NULL REFERENCES turnos(id),
        numero    INTEGER NOT NULL,
        inicio    TEXT    NOT NULL,
        fim       TEXT,
        valor     REAL,
        rejeicoes INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // Eventos (state-change events)
    await db.execute('''
      CREATE TABLE eventos (
        id              INTEGER PRIMARY KEY AUTOINCREMENT,
        turno_id        INTEGER NOT NULL REFERENCES turnos(id),
        pedido_id       INTEGER REFERENCES pedidos(id),
        timestamp       TEXT    NOT NULL,
        latitude        REAL,
        longitude       REAL,
        precisao_gps    REAL,
        estado_anterior TEXT,
        estado_atual    TEXT    NOT NULL
      )
    ''');

    // GPS track points
    await db.execute('''
      CREATE TABLE gps_tracks (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        turno_id   INTEGER NOT NULL REFERENCES turnos(id),
        timestamp  TEXT    NOT NULL,
        latitude   REAL    NOT NULL,
        longitude  REAL    NOT NULL,
        precisao   REAL,
        altitude   REAL,
        velocidade REAL
      )
    ''');

    // Notas
    await db.execute('''
      CREATE TABLE notas (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        turno_id   INTEGER NOT NULL REFERENCES turnos(id),
        pedido_id  INTEGER REFERENCES pedidos(id),
        estado     TEXT,
        timestamp  TEXT    NOT NULL,
        texto      TEXT    NOT NULL,
        latitude   REAL,
        longitude  REAL
      )
    ''');

    // Fotografias
    await db.execute('''
      CREATE TABLE fotografias (
        id                INTEGER PRIMARY KEY AUTOINCREMENT,
        turno_id          INTEGER NOT NULL REFERENCES turnos(id),
        pedido_id         INTEGER REFERENCES pedidos(id),
        estado            TEXT,
        timestamp         TEXT    NOT NULL,
        latitude          REAL,
        longitude         REAL,
        caminho_ficheiro  TEXT    NOT NULL
      )
    ''');
  }

  // ─── Turnos ─────────────────────────────────────────────────────────────────

  Future<int> insertTurno(Turno turno) async {
    final db = await database;
    return db.insert('turnos', turno.toMap());
  }

  Future<void> updateTurno(Turno turno) async {
    final db = await database;
    await db.update('turnos', turno.toMap(),
        where: 'id = ?', whereArgs: [turno.id]);
  }

  Future<Turno?> getTurno(int id) async {
    final db = await database;
    final rows = await db.query('turnos', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Turno.fromMap(rows.first);
  }

  /// Returns the last open (not yet finished) shift, if any.
  Future<Turno?> getOpenTurno() async {
    final db = await database;
    final rows = await db.query('turnos',
        where: 'fim IS NULL', orderBy: 'inicio DESC', limit: 1);
    return rows.isEmpty ? null : Turno.fromMap(rows.first);
  }

  Future<List<Turno>> getAllTurnos() async {
    final db = await database;
    final rows = await db.query('turnos', orderBy: 'inicio DESC');
    return rows.map(Turno.fromMap).toList();
  }

  // ─── Pedidos ─────────────────────────────────────────────────────────────────

  Future<int> insertPedido(Pedido pedido) async {
    final db = await database;
    return db.insert('pedidos', pedido.toMap());
  }

  Future<void> updatePedido(Pedido pedido) async {
    final db = await database;
    await db.update('pedidos', pedido.toMap(),
        where: 'id = ?', whereArgs: [pedido.id]);
  }

  Future<Pedido?> getPedido(int id) async {
    final db = await database;
    final rows = await db.query('pedidos', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Pedido.fromMap(rows.first);
  }

  /// Returns the last open (not yet finished) order for a given shift.
  Future<Pedido?> getOpenPedido(int turnoId) async {
    final db = await database;
    final rows = await db.query('pedidos',
        where: 'turno_id = ? AND fim IS NULL',
        whereArgs: [turnoId],
        orderBy: 'inicio DESC',
        limit: 1);
    return rows.isEmpty ? null : Pedido.fromMap(rows.first);
  }

  Future<List<Pedido>> getPedidosByTurno(int turnoId) async {
    final db = await database;
    final rows = await db.query('pedidos',
        where: 'turno_id = ?', whereArgs: [turnoId], orderBy: 'numero ASC');
    return rows.map(Pedido.fromMap).toList();
  }

  Future<int> countPedidos(int turnoId) async {
    final db = await database;
    final result =
        await db.rawQuery('SELECT COUNT(*) as c FROM pedidos WHERE turno_id = ?', [turnoId]);
    return (result.first['c'] as int?) ?? 0;
  }

  // ─── Eventos ─────────────────────────────────────────────────────────────────

  Future<int> insertEvento(Evento evento) async {
    final db = await database;
    return db.insert('eventos', evento.toMap());
  }

  Future<void> deleteEvento(int id) async {
    final db = await database;
    await db.delete('eventos', where: 'id = ?', whereArgs: [id]);
  }

  Future<Evento?> getLastEvento(int turnoId) async {
    final db = await database;
    final rows = await db.query('eventos',
        where: 'turno_id = ?',
        whereArgs: [turnoId],
        orderBy: 'timestamp DESC',
        limit: 1);
    return rows.isEmpty ? null : Evento.fromMap(rows.first);
  }

  Future<List<Evento>> getEventosByTurno(int turnoId) async {
    final db = await database;
    final rows = await db.query('eventos',
        where: 'turno_id = ?', whereArgs: [turnoId], orderBy: 'timestamp ASC');
    return rows.map(Evento.fromMap).toList();
  }

  // ─── GPS ─────────────────────────────────────────────────────────────────────

  Future<int> insertGpsPoint(GpsPoint point) async {
    final db = await database;
    return db.insert('gps_tracks', point.toMap());
  }

  Future<List<GpsPoint>> getGpsPointsByTurno(int turnoId) async {
    final db = await database;
    final rows = await db.query('gps_tracks',
        where: 'turno_id = ?', whereArgs: [turnoId], orderBy: 'timestamp ASC');
    return rows.map(GpsPoint.fromMap).toList();
  }

  // ─── Notas ───────────────────────────────────────────────────────────────────

  Future<int> insertNota(Nota nota) async {
    final db = await database;
    return db.insert('notas', nota.toMap());
  }

  Future<List<Nota>> getNotasByTurno(int turnoId) async {
    final db = await database;
    final rows = await db.query('notas',
        where: 'turno_id = ?', whereArgs: [turnoId], orderBy: 'timestamp ASC');
    return rows.map(Nota.fromMap).toList();
  }

  // ─── Fotografias ─────────────────────────────────────────────────────────────

  Future<int> insertFotografia(Fotografia foto) async {
    final db = await database;
    return db.insert('fotografias', foto.toMap());
  }

  Future<List<Fotografia>> getFotografiasByTurno(int turnoId) async {
    final db = await database;
    final rows = await db.query('fotografias',
        where: 'turno_id = ?', whereArgs: [turnoId], orderBy: 'timestamp ASC');
    return rows.map(Fotografia.fromMap).toList();
  }

  // ─── Statistics ──────────────────────────────────────────────────────────────

  /// Computes total distance (metres) for a shift from its GPS track.
  double computeDistancia(List<GpsPoint> points) {
    if (points.length < 2) return 0;
    double total = 0;
    for (int i = 1; i < points.length; i++) {
      total += _haversine(
        points[i - 1].latitude,
        points[i - 1].longitude,
        points[i].latitude,
        points[i].longitude,
      );
    }
    return total;
  }

  double _haversine(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0; // Earth radius in metres
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return r * 2 * math.asin(math.sqrt(a));
  }

  double _deg2rad(double d) => d * math.pi / 180;
}
