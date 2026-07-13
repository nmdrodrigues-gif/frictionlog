import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/database_helper.dart';
import '../models/pedido.dart';
import '../models/gps_point.dart';
import '../models/turno.dart';
import '../services/export_service.dart';
import '../services/gps_service.dart';
import '../state_machine/order_state_machine.dart';
import '../models/evento.dart';
import 'shift_start_screen.dart';

/// Post-shift summary screen shown after a shift ends.
/// Displays quick validation statistics and allows export.
class SummaryScreen extends StatefulWidget {
  final Turno turno;
  const SummaryScreen({super.key, required this.turno});

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  final _db = DatabaseHelper.instance;
  final _fmt = DateFormat('dd/MM/yyyy HH:mm');

  bool _loading = true;
  bool _exporting = false;

  // Statistics
  int _numPedidos = 0;
  double _distanciaKm = 0;
  double? _valorMedio;
  int _totalRejeicoes = 0;
  int? _duracaoMediaPedidoSeg;
  Map<String, int> _tempoEstado = {};
  int _duracaoTurnoMin = 0;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final turnoId = widget.turno.id!;
    final pedidos = await _db.getPedidosByTurno(turnoId);
    final gpsPoints = await _db.getGpsPointsByTurno(turnoId);
    final eventos = await _db.getEventosByTurno(turnoId);

    final distKm = GpsService.totalDistanceKm(gpsPoints);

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
    final duracaoMedia = duracoesPedidos.isEmpty
        ? null
        : (duracoesPedidos.reduce((a, b) => a + b) / duracoesPedidos.length)
            .round();

    // Time per state (seconds)
    final tempoEstado = <String, int>{};
    for (int i = 1; i < eventos.length; i++) {
      final estado = eventos[i - 1].estadoAtual;
      final dur =
          eventos[i].timestamp.difference(eventos[i - 1].timestamp).inSeconds;
      tempoEstado[estado] = (tempoEstado[estado] ?? 0) + dur;
    }

    final duracaoTurnoMin = widget.turno.fim != null
        ? widget.turno.fim!.difference(widget.turno.inicio).inMinutes
        : 0;

    setState(() {
      _numPedidos = pedidos.length;
      _distanciaKm = distKm;
      _valorMedio = valorMedio;
      _totalRejeicoes = totalRejeicoes;
      _duracaoMediaPedidoSeg = duracaoMedia;
      _tempoEstado = tempoEstado;
      _duracaoTurnoMin = duracaoTurnoMin;
      _loading = false;
    });
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      await ExportService.instance.export(widget.turno);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _newShift() {
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const ShiftStartScreen()),
      (_) => false,
    );
  }

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Resumo do Turno',
                      style: TextStyle(
                        color: Color(0xFFE0E0E0),
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.turno.estafetaId} · ${widget.turno.plataforma}',
                      style: const TextStyle(
                          color: Color(0xFF9E9E9E), fontSize: 14),
                    ),
                    Text(
                      '${_fmt.format(widget.turno.inicio)} → ${widget.turno.fim != null ? _fmt.format(widget.turno.fim!) : '—'}',
                      style: const TextStyle(
                          color: Color(0xFF616161), fontSize: 12),
                    ),
                    const SizedBox(height: 24),

                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            _statRow('Duração do turno',
                                '$_duracaoTurnoMin min'),
                            _statRow('Nº de pedidos', '$_numPedidos'),
                            _statRow('Distância percorrida',
                                '${_distanciaKm.toStringAsFixed(2)} km'),
                            _statRow(
                                'Duração média por pedido',
                                _duracaoMediaPedidoSeg != null
                                    ? _formatDuration(_duracaoMediaPedidoSeg!)
                                    : '—'),
                            _statRow(
                                'Valor médio',
                                _valorMedio != null
                                    ? '€${_valorMedio!.toStringAsFixed(2)}'
                                    : '—'),
                            _statRow('Total rejeições',
                                '$_totalRejeicoes'),
                            const SizedBox(height: 16),
                            // Time per state
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Tempo por estado',
                                style: TextStyle(
                                    color: Color(0xFF9E9E9E), fontSize: 13),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ..._tempoEstado.entries.map((e) => _statRow(
                                e.key, _formatDuration(e.value))),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Export button
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _exporting ? null : _export,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1565C0),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: _exporting
                            ? const CircularProgressIndicator(
                                color: Colors.white)
                            : const Text(
                                '📤 Exportar dados',
                                style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // New shift button
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _newShift,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                              color: Color(0xFF424242)),
                          foregroundColor: const Color(0xFF9E9E9E),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Novo turno'),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _statRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  color: Color(0xFF9E9E9E), fontSize: 14)),
          Text(value,
              style: const TextStyle(
                  color: Color(0xFFE0E0E0),
                  fontSize: 16,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
