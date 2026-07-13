import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../db/database_helper.dart';
import '../models/turno.dart';
import '../models/pedido.dart';
import '../models/evento.dart';
import '../models/gps_point.dart';
import '../models/nota.dart';
import '../models/fotografia.dart';
import '../services/gps_service.dart';

/// Handles exporting all shift data to files and sharing them.
///
/// Files produced:
///   events.csv    – every state-change event
///   gps.csv       – raw GPS track
///   orders.xlsx   – order summary spreadsheet
///   route.gpx     – GPS track in GPX format
///   route.geojson – GPS track as GeoJSON LineString
///   metadata.json – shift summary / statistics
///   photos/       – copies of all photos (already on device, referenced)
class ExportService {
  ExportService._();
  static final ExportService instance = ExportService._();

  final _fmt = DateFormat('yyyyMMdd_HHmmss');
  final _iso = DateFormat("yyyy-MM-dd'T'HH:mm:ss");

  /// Exports all data for [turno] and shares the directory.
  /// Returns the export directory path.
  Future<String> export(Turno turno) async {
    final db = DatabaseHelper.instance;
    final turnoId = turno.id!;

    final pedidos = await db.getPedidosByTurno(turnoId);
    final eventos = await db.getEventosByTurno(turnoId);
    final gpsPoints = await db.getGpsPointsByTurno(turnoId);
    final notas = await db.getNotasByTurno(turnoId);
    final fotos = await db.getFotografiasByTurno(turnoId);

    final dir = await _exportDir(turno);

    await Future.wait([
      _writeEventsCsv(dir, eventos, turno, pedidos),
      _writeGpsCsv(dir, gpsPoints),
      _writeOrdersXlsx(dir, pedidos, eventos, notas),
      _writeGpx(dir, gpsPoints, turno),
      _writeGeoJson(dir, gpsPoints),
      _writeMetadata(dir, turno, pedidos, gpsPoints, eventos),
    ]);

    await _copyPhotos(dir, fotos);
    await _shareDir(dir, turno);

    return dir.path;
  }

  // ─── Directory ─────────────────────────────────────────────────────────────

  Future<Directory> _exportDir(Turno turno) async {
    final base = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final name =
        'FrictionLog_${turno.estafetaId}_${_fmt.format(turno.inicio)}';
    final dir = Directory('${base.path}/$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  // ─── events.csv ────────────────────────────────────────────────────────────

  Future<void> _writeEventsCsv(Directory dir, List<Evento> eventos,
      Turno turno, List<Pedido> pedidos) async {
    final rows = <List<dynamic>>[
      [
        'turno_id',
        'pedido_id',
        'pedido_numero',
        'timestamp',
        'latitude',
        'longitude',
        'precisao_gps',
        'estado_anterior',
        'estado_atual',
      ],
    ];

    final pedidoMap = {for (final p in pedidos) p.id: p};

    for (final e in eventos) {
      final pNum = e.pedidoId != null ? pedidoMap[e.pedidoId]?.numero : null;
      rows.add([
        e.turnoId,
        e.pedidoId ?? '',
        pNum ?? '',
        _iso.format(e.timestamp),
        e.latitude ?? '',
        e.longitude ?? '',
        e.precisaoGps ?? '',
        e.estadoAnterior ?? '',
        e.estadoAtual,
      ]);
    }

    final csv = const ListToCsvConverter().convert(rows);
    await File('${dir.path}/events.csv').writeAsString(csv);
  }

  // ─── gps.csv ───────────────────────────────────────────────────────────────

  Future<void> _writeGpsCsv(Directory dir, List<GpsPoint> points) async {
    final rows = <List<dynamic>>[
      [
        'timestamp',
        'latitude',
        'longitude',
        'precisao',
        'altitude',
        'velocidade',
      ],
    ];
    for (final p in points) {
      rows.add([
        _iso.format(p.timestamp),
        p.latitude,
        p.longitude,
        p.precisao ?? '',
        p.altitude ?? '',
        p.velocidade ?? '',
      ]);
    }
    final csv = const ListToCsvConverter().convert(rows);
    await File('${dir.path}/gps.csv').writeAsString(csv);
  }

  // ─── orders.xlsx ──────────────────────────────────────────────────────────

  Future<void> _writeOrdersXlsx(Directory dir, List<Pedido> pedidos,
      List<Evento> eventos, List<Nota> notas) async {
    final excel = Excel.createExcel();

    // Sheet 1: Orders summary
    final ordersSheet = excel['Pedidos'];
    excel.setDefaultSheet('Pedidos');

    _xlsxRow(ordersSheet, 0, [
      'Nº Pedido',
      'Início',
      'Fim',
      'Duração (min)',
      'Valor (€)',
      'Rejeições',
    ]);

    for (int i = 0; i < pedidos.length; i++) {
      final p = pedidos[i];
      final durMin = p.fim != null
          ? p.fim!.difference(p.inicio).inMinutes.toDouble()
          : null;
      _xlsxRow(ordersSheet, i + 1, [
        p.numero,
        _iso.format(p.inicio),
        p.fim != null ? _iso.format(p.fim!) : '',
        durMin ?? '',
        p.valor ?? '',
        p.rejeicoes,
      ]);
    }

    // Sheet 2: Events
    final evSheet = excel['Eventos'];
    _xlsxRow(evSheet, 0, [
      'Pedido ID',
      'Timestamp',
      'Estado Anterior',
      'Estado Atual',
      'Latitude',
      'Longitude',
    ]);
    for (int i = 0; i < eventos.length; i++) {
      final e = eventos[i];
      _xlsxRow(evSheet, i + 1, [
        e.pedidoId ?? '',
        _iso.format(e.timestamp),
        e.estadoAnterior ?? '',
        e.estadoAtual,
        e.latitude ?? '',
        e.longitude ?? '',
      ]);
    }

    // Sheet 3: Notes
    final notasSheet = excel['Notas'];
    _xlsxRow(notasSheet, 0, [
      'Pedido ID',
      'Estado',
      'Timestamp',
      'Texto',
      'Latitude',
      'Longitude',
    ]);
    for (int i = 0; i < notas.length; i++) {
      final n = notas[i];
      _xlsxRow(notasSheet, i + 1, [
        n.pedidoId ?? '',
        n.estado ?? '',
        _iso.format(n.timestamp),
        n.texto,
        n.latitude ?? '',
        n.longitude ?? '',
      ]);
    }

    final bytes = excel.save();
    if (bytes != null) {
      await File('${dir.path}/orders.xlsx').writeAsBytes(bytes);
    }
  }

  void _xlsxRow(Sheet sheet, int row, List<dynamic> values) {
    for (int col = 0; col < values.length; col++) {
      final v = values[col];
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row))
          .value = v is num
          ? DoubleCellValue(v.toDouble())
          : TextCellValue(v.toString());
    }
  }

  // ─── route.gpx ────────────────────────────────────────────────────────────

  Future<void> _writeGpx(
      Directory dir, List<GpsPoint> points, Turno turno) async {
    final buf = StringBuffer();
    buf.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buf.writeln(
        '<gpx version="1.1" creator="FrictionLog" xmlns="http://www.topografix.com/GPX/1/1">');
    buf.writeln('  <metadata>');
    buf.writeln('    <name>FrictionLog – ${turno.estafetaId}</name>');
    buf.writeln('    <time>${_iso.format(turno.inicio)}</time>');
    buf.writeln('  </metadata>');
    buf.writeln('  <trk>');
    buf.writeln('    <name>Turno ${turno.id}</name>');
    buf.writeln('    <trkseg>');
    for (final p in points) {
      buf.write(
          '      <trkpt lat="${p.latitude}" lon="${p.longitude}">');
      if (p.altitude != null) buf.write('<ele>${p.altitude}</ele>');
      buf.write('<time>${_iso.format(p.timestamp)}Z</time>');
      buf.writeln('</trkpt>');
    }
    buf.writeln('    </trkseg>');
    buf.writeln('  </trk>');
    buf.writeln('</gpx>');
    await File('${dir.path}/route.gpx').writeAsString(buf.toString());
  }

  // ─── route.geojson ────────────────────────────────────────────────────────

  Future<void> _writeGeoJson(Directory dir, List<GpsPoint> points) async {
    final coords = points
        .map((p) => [
              p.longitude,
              p.latitude,
              if (p.altitude != null) p.altitude!,
            ])
        .toList();

    final geojson = {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates': coords,
          },
          'properties': {},
        }
      ],
    };

    await File('${dir.path}/route.geojson')
        .writeAsString(const JsonEncoder.withIndent('  ').convert(geojson));
  }

  // ─── metadata.json ────────────────────────────────────────────────────────

  Future<void> _writeMetadata(
    Directory dir,
    Turno turno,
    List<Pedido> pedidos,
    List<GpsPoint> gpsPoints,
    List<Evento> eventos,
  ) async {
    final duracaoMin = turno.fim != null
        ? turno.fim!.difference(turno.inicio).inMinutes
        : null;
    final distKm = GpsService.totalDistanceKm(gpsPoints);

    // Time per state
    final tempoEstado = <String, int>{};
    for (int i = 1; i < eventos.length; i++) {
      final estado = eventos[i - 1].estadoAtual;
      final dur =
          eventos[i].timestamp.difference(eventos[i - 1].timestamp).inSeconds;
      tempoEstado[estado] = (tempoEstado[estado] ?? 0) + dur;
    }

    final valoresPedidos =
        pedidos.where((p) => p.valor != null).map((p) => p.valor!).toList();
    final valorMedio = valoresPedidos.isEmpty
        ? null
        : valoresPedidos.reduce((a, b) => a + b) / valoresPedidos.length;

    final totalRejeicoes =
        pedidos.fold<int>(0, (sum, p) => sum + p.rejeicoes);

    final duracoesPedidos = pedidos
        .where((p) => p.fim != null)
        .map((p) => p.fim!.difference(p.inicio).inSeconds)
        .toList();
    final duracaoMediaPedido = duracoesPedidos.isEmpty
        ? null
        : duracoesPedidos.reduce((a, b) => a + b) / duracoesPedidos.length;

    final meta = {
      'turno_id': turno.id,
      'estafeta_id': turno.estafetaId,
      'plataforma': turno.plataforma,
      'observacoes': turno.observacoes,
      'inicio': _iso.format(turno.inicio),
      'fim': turno.fim != null ? _iso.format(turno.fim!) : null,
      'duracao_minutos': duracaoMin,
      'num_pedidos': pedidos.length,
      'distancia_km': distKm.toStringAsFixed(3),
      'tempo_por_estado_segundos': tempoEstado,
      'duracao_media_pedido_segundos': duracaoMediaPedido?.round(),
      'valor_medio_pedido_euros': valorMedio != null
          ? double.parse(valorMedio.toStringAsFixed(2))
          : null,
      'total_rejeicoes': totalRejeicoes,
      'num_pontos_gps': gpsPoints.length,
      'exportado_em': _iso.format(DateTime.now()),
    };

    await File('${dir.path}/metadata.json')
        .writeAsString(const JsonEncoder.withIndent('  ').convert(meta));
  }

  // ─── Photos ───────────────────────────────────────────────────────────────

  Future<void> _copyPhotos(Directory dir, List<Fotografia> fotos) async {
    if (fotos.isEmpty) return;
    final photosDir = Directory('${dir.path}/photos');
    if (!photosDir.existsSync()) photosDir.createSync();

    for (final foto in fotos) {
      final src = File(foto.caminhoFicheiro);
      if (src.existsSync()) {
        final name = foto.caminhoFicheiro.split(Platform.pathSeparator).last;
        await src.copy('${photosDir.path}/$name');
      }
    }
  }

  // ─── Share ────────────────────────────────────────────────────────────────

  Future<void> _shareDir(Directory dir, Turno turno) async {
    final files = dir
        .listSync()
        .whereType<File>()
        .map((f) => XFile(f.path))
        .toList();
    if (files.isNotEmpty) {
      await Share.shareXFiles(
        files,
        subject:
            'FrictionLog – ${turno.estafetaId} – ${_fmt.format(turno.inicio)}',
      );
    }
  }
}
