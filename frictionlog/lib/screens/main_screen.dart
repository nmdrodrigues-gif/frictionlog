import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../db/database_helper.dart';
import '../models/evento.dart';
import '../models/fotografia.dart';
import '../models/nota.dart';
import '../models/pedido.dart';
import '../models/turno.dart';
import '../services/export_service.dart';
import '../services/gps_service.dart';
import '../state_machine/order_state_machine.dart';
import 'shift_start_screen.dart';
import 'summary_screen.dart';

/// The single main screen shown during an active shift.
/// Handles state machine transitions, GPS status, battery,
/// bottom action buttons and the 20-second undo window.
class MainScreen extends StatefulWidget {
  final Turno turno;
  const MainScreen({super.key, required this.turno});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final _db = DatabaseHelper.instance;
  final _gps = GpsService.instance;
  final _battery = Battery();
  final _picker = ImagePicker();
  final _machine = OrderStateMachine();

  late Turno _turno;
  Pedido? _currentPedido;
  int _pedidoCount = 0;
  int _batteryLevel = 100;
  bool _gpsActive = false;

  // ── Undo state ──────────────────────────────────────────────────────────────
  OrderState? _undoPreviousState;
  int? _undoEventoId;
  Timer? _undoTimer;
  int _undoSecondsLeft = 0;

  // ── Elapsed time ticker ─────────────────────────────────────────────────────
  Timer? _ticker;
  DateTime? _stateEnteredAt;

  // ── Repositioning multi-action ──────────────────────────────────────────────
  bool _showRepoOptions = false;

  @override
  void initState() {
    super.initState();
    _turno = widget.turno;
    _initAsync();
    _startTicker();
    _pollBattery();
  }

  Future<void> _initAsync() async {
    // Recover open pedido if app was restarted mid-shift.
    final openPedido = await _db.getOpenPedido(_turno.id!);
    final count = await _db.countPedidos(_turno.id!);

    if (openPedido != null) {
      // Recover state from last evento
      final lastEvent = await _db.getLastEvento(_turno.id!);
      if (lastEvent != null) {
        final recovered = _stateFromLabel(lastEvent.estadoAtual);
        _machine.revert(recovered);
      }
      setState(() {
        _currentPedido = openPedido;
        _pedidoCount = count;
        _stateEnteredAt = DateTime.now();
      });
    } else if (count == 0) {
      // Brand new shift – start first pedido immediately in WAITING
      await _startNewPedido();
    }

    setState(() => _gpsActive = _gps.isRunning);
  }

  void _startTicker() {
    _stateEnteredAt = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _pollBattery() async {
    while (mounted) {
      final level = await _battery.batteryLevel;
      if (mounted) setState(() => _batteryLevel = level);
      await Future.delayed(const Duration(minutes: 1));
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _undoTimer?.cancel();
    super.dispose();
  }

  // ─── State helpers ──────────────────────────────────────────────────────────

  OrderState _stateFromLabel(String label) {
    return OrderState.values.firstWhere(
      (s) => OrderStateMachine.labelFor(s) == label,
      orElse: () => OrderState.waiting,
    );
  }

  String get _elapsedInState {
    if (_stateEnteredAt == null) return '00:00';
    final dur = DateTime.now().difference(_stateEnteredAt!);
    final m = dur.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = dur.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ─── Transition ─────────────────────────────────────────────────────────────

  Future<void> _applyAction(StateAction action) async {
    final previousState = _machine.current;
    final pos = _gps.lastPosition;
    final now = DateTime.now();

    // End current pedido if needed
    if (action.endsOrder && _currentPedido != null) {
      final closed = _currentPedido!.copyWith(fim: now);
      await _db.updatePedido(closed);
      _currentPedido = closed;
    }

    // Record the event BEFORE machine transition (for undo)
    _machine.apply(action);

    if (!action.endsShift) {
      // Start new pedido if needed
      if (action.startsNewOrder) {
        await _startNewPedido();
      } else if (_currentPedido == null) {
        await _startNewPedido();
      }
    }

    // Persist the state-change event
    final evento = Evento(
      turnoId: _turno.id!,
      pedidoId: _currentPedido?.id,
      timestamp: now,
      latitude: pos?.latitude,
      longitude: pos?.longitude,
      precisaoGps: pos?.accuracy,
      estadoAnterior: OrderStateMachine.labelFor(previousState),
      estadoAtual: OrderStateMachine.labelFor(_machine.current),
    );
    final eventoId = await _db.insertEvento(evento);

    // Start undo window
    _startUndo(previousState, eventoId);

    setState(() {
      _stateEnteredAt = now;
      _showRepoOptions = _machine.current == OrderState.repositioning;
    });

    if (action.endsShift) {
      await _endShift();
    }
  }

  Future<void> _startNewPedido() async {
    final count = await _db.countPedidos(_turno.id!);
    final pedido = Pedido(
      turnoId: _turno.id!,
      numero: count + 1,
      inicio: DateTime.now(),
    );
    final id = await _db.insertPedido(pedido);
    _currentPedido = pedido.copyWith(id: id);
    _pedidoCount = count + 1;
  }

  // ─── Undo ───────────────────────────────────────────────────────────────────

  void _startUndo(OrderState previous, int eventoId) {
    _undoTimer?.cancel();
    _undoPreviousState = previous;
    _undoEventoId = eventoId;
    _undoSecondsLeft = 20;
    _undoTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _undoSecondsLeft--);
      if (_undoSecondsLeft <= 0) {
        t.cancel();
        setState(() {
          _undoPreviousState = null;
          _undoEventoId = null;
        });
      }
    });
  }

  Future<void> _undoLastState() async {
    if (_undoPreviousState == null || _undoEventoId == null) return;
    _undoTimer?.cancel();

    // Delete the evento
    await _db.deleteEvento(_undoEventoId!);

    // If we had just closed a pedido, reopen it
    if (_currentPedido?.fim != null) {
      final reopened = _currentPedido!.copyWith(fim: null);
      await _db.updatePedido(reopened);
      _currentPedido = reopened;
    }

    _machine.revert(_undoPreviousState!);

    setState(() {
      _undoPreviousState = null;
      _undoEventoId = null;
      _undoSecondsLeft = 0;
      _stateEnteredAt = DateTime.now();
      _showRepoOptions = _machine.current == OrderState.repositioning;
    });
  }

  // ─── End shift ──────────────────────────────────────────────────────────────

  Future<void> _endShift() async {
    final now = DateTime.now();
    if (_currentPedido?.fim == null && _currentPedido != null) {
      final closed = _currentPedido!.copyWith(fim: now);
      await _db.updatePedido(closed);
    }
    final closedTurno = _turno.copyWith(fim: now);
    await _db.updateTurno(closedTurno);
    _turno = closedTurno;

    await _gps.stop();

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => SummaryScreen(turno: closedTurno),
      ),
    );
  }

  Future<void> _confirmEndShift() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Terminar turno?'),
        content: const Text('Confirma que queres terminar o turno agora?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Terminar')),
        ],
      ),
    );
    if (ok == true) await _endShift();
  }

  // ─── Bottom actions ─────────────────────────────────────────────────────────

  Future<void> _takePhoto() async {
    final xfile = await _picker.pickImage(source: ImageSource.camera);
    if (xfile == null) return;

    final pos = _gps.lastPosition;
    final now = DateTime.now();

    // Save to app documents dir
    final docsDir = await getApplicationDocumentsDirectory();
    final photosDir =
        Directory('${docsDir.path}/photos/${_turno.id}');
    photosDir.createSync(recursive: true);
    final dest = '${photosDir.path}/${now.millisecondsSinceEpoch}.jpg';
    await File(xfile.path).copy(dest);

    final foto = Fotografia(
      turnoId: _turno.id!,
      pedidoId: _currentPedido?.id,
      estado: OrderStateMachine.labelFor(_machine.current),
      timestamp: now,
      latitude: pos?.latitude,
      longitude: pos?.longitude,
      caminhoFicheiro: dest,
    );
    await _db.insertFotografia(foto);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Fotografia guardada')));
    }
  }

  Future<void> _addNote() async {
    String text = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nota'),
        content: TextField(
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Escreve aqui...'),
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true || text.trim().isEmpty) return;

    final pos = _gps.lastPosition;
    final nota = Nota(
      turnoId: _turno.id!,
      pedidoId: _currentPedido?.id,
      estado: OrderStateMachine.labelFor(_machine.current),
      timestamp: DateTime.now(),
      texto: text.trim(),
      latitude: pos?.latitude,
      longitude: pos?.longitude,
    );
    await _db.insertNota(nota);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Nota guardada')));
    }
  }

  Future<void> _registerValue() async {
    final controller = TextEditingController(
        text: _currentPedido?.valor?.toStringAsFixed(2) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Valor do pedido (€)'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: 'Ex: 4.50'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    final val = double.tryParse(controller.text.replaceAll(',', '.'));
    if (_currentPedido == null) return;
    final updated = _currentPedido!.copyWith(valor: val, clearValor: val == null);
    await _db.updatePedido(updated);
    setState(() => _currentPedido = updated);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(val != null ? 'Valor: €${val.toStringAsFixed(2)}' : 'Valor removido')));
    }
  }

  Future<void> _incrementRejeicoes() async {
    if (_currentPedido == null) return;
    final updated =
        _currentPedido!.copyWith(rejeicoes: _currentPedido!.rejeicoes + 1);
    await _db.updatePedido(updated);
    setState(() => _currentPedido = updated);
  }

  Future<void> _exportData() async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Text('A exportar…'),
          ]),
        ),
      );
      await ExportService.instance.export(_turno);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro na exportação: $e')));
      }
    }
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final actions = _machine.availableActions;
    final isRepo = _machine.current == OrderState.repositioning;

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            const Divider(color: Color(0xFF2A2A2A), height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  children: [
                    // Undo button (20-second window)
                    if (_undoPreviousState != null)
                      _buildUndoButton(),
                    const Spacer(),
                    // Main action button(s)
                    if (isRepo && _showRepoOptions)
                      ..._buildRepoButtons(actions)
                    else
                      _buildMainButton(actions.first),
                    const Spacer(),
                  ],
                ),
              ),
            ),
            const Divider(color: Color(0xFF2A2A2A), height: 1),
            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  // ─── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Container(
      color: const Color(0xFF1A1A1A),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _turno.estafetaId,
                  style: const TextStyle(
                      color: Color(0xFFE0E0E0),
                      fontSize: 18,
                      fontWeight: FontWeight.bold),
                ),
              ),
              // GPS indicator
              Row(
                children: [
                  Icon(Icons.gps_fixed,
                      size: 14,
                      color: _gpsActive
                          ? const Color(0xFF4CAF50)
                          : const Color(0xFFEF5350)),
                  const SizedBox(width: 4),
                  Text(
                    _gpsActive ? 'GPS' : 'GPS off',
                    style: TextStyle(
                        color: _gpsActive
                            ? const Color(0xFF4CAF50)
                            : const Color(0xFFEF5350),
                        fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              // Battery
              Row(
                children: [
                  const Icon(Icons.battery_std,
                      size: 14, color: Color(0xFF9E9E9E)),
                  Text('$_batteryLevel%',
                      style: const TextStyle(
                          color: Color(0xFF9E9E9E), fontSize: 12)),
                ],
              ),
              const SizedBox(width: 12),
              // End shift button
              GestureDetector(
                onTap: _confirmEndShift,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB71C1C),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('⏹ Terminar',
                      style:
                          TextStyle(color: Colors.white, fontSize: 13)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _headerChip('Turno', '${_turno.id}'),
              const SizedBox(width: 8),
              _headerChip('Pedido', '$_pedidoCount'),
              const SizedBox(width: 8),
              _headerChip('Rejeições', '${_currentPedido?.rejeicoes ?? 0}'),
              const Spacer(),
              _headerChip('⏱', _elapsedInState),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _stateColor(_machine.current).withOpacity(0.2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: _stateColor(_machine.current), width: 1),
            ),
            child: Text(
              _machine.currentLabel.toUpperCase(),
              style: TextStyle(
                color: _stateColor(_machine.current),
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(4),
      ),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
                text: '$label: ',
                style: const TextStyle(
                    color: Color(0xFF9E9E9E), fontSize: 12)),
            TextSpan(
                text: value,
                style: const TextStyle(
                    color: Color(0xFFE0E0E0),
                    fontSize: 13,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Color _stateColor(OrderState state) {
    switch (state) {
      case OrderState.waiting:
        return const Color(0xFF9E9E9E);
      case OrderState.orderAssigned:
        return const Color(0xFF42A5F5);
      case OrderState.arrivalPickup:
        return const Color(0xFFFFB74D);
      case OrderState.orderCollected:
        return const Color(0xFF66BB6A);
      case OrderState.arrivalDelivery:
        return const Color(0xFFAB47BC);
      case OrderState.deliveryComplete:
        return const Color(0xFF26C6DA);
      case OrderState.repositioning:
        return const Color(0xFFFF7043);
    }
  }

  // ─── Main button ─────────────────────────────────────────────────────────────

  Widget _buildMainButton(StateAction action) {
    return SizedBox(
      width: double.infinity,
      height: 120,
      child: ElevatedButton(
        onPressed: () => _applyAction(action),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1565C0),
          foregroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 4,
        ),
        child: Text(
          action.label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  List<Widget> _buildRepoButtons(List<StateAction> actions) {
    return actions.map((a) {
      final color = a.endsShift
          ? const Color(0xFFB71C1C)
          : a.startsNewOrder
              ? const Color(0xFF2E7D32)
              : const Color(0xFF1565C0);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(
          width: double.infinity,
          height: 80,
          child: ElevatedButton(
            onPressed: () => _applyAction(a),
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              a.label,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      );
    }).toList();
  }

  // ─── Undo ────────────────────────────────────────────────────────────────────

  Widget _buildUndoButton() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: _undoLastState,
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFFFF7043)),
            foregroundColor: const Color(0xFFFF7043),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          child: Text(
            'Corrigir último estado  ($_undoSecondsLeft s)',
            style: const TextStyle(fontSize: 15),
          ),
        ),
      ),
    );
  }

  // ─── Bottom bar ──────────────────────────────────────────────────────────────

  Widget _buildBottomBar() {
    return Container(
      color: const Color(0xFF1A1A1A),
      padding:
          const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _bottomBtn('📷', 'Foto', _takePhoto),
          _bottomBtn('📝', 'Nota', _addNote),
          _bottomBtn('💶', 'Valor', _registerValue),
          _bottomBtn('↺', 'Rejeições\n(${_currentPedido?.rejeicoes ?? 0})',
              _incrementRejeicoes),
          _bottomBtn('📤', 'Exportar', _exportData),
        ],
      ),
    );
  }

  Widget _bottomBtn(String icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: const TextStyle(fontSize: 22)),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Color(0xFF9E9E9E), fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
