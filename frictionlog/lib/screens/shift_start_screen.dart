import 'package:flutter/material.dart';

import '../db/database_helper.dart';
import '../models/turno.dart';
import '../services/gps_service.dart';
import 'main_screen.dart';

/// Screen shown before a shift starts.
/// The researcher fills in the courier ID, platform, and optional notes,
/// then taps "Iniciar Turno" to begin recording.
class ShiftStartScreen extends StatefulWidget {
  const ShiftStartScreen({super.key});

  @override
  State<ShiftStartScreen> createState() => _ShiftStartScreenState();
}

class _ShiftStartScreenState extends State<ShiftStartScreen> {
  final _formKey = GlobalKey<FormState>();
  final _estafetaCtrl = TextEditingController();
  final _observacoesCtrl = TextEditingController();

  // Common platform names – researcher can also type freely.
  static const _platforms = [
    'Uber Eats',
    'Glovo',
    'Bolt Food',
    'Stuart',
    'Outra',
  ];

  String _selectedPlatform = _platforms.first;
  bool _starting = false;

  @override
  void dispose() {
    _estafetaCtrl.dispose();
    _observacoesCtrl.dispose();
    super.dispose();
  }

  Future<void> _startShift() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _starting = true);

    try {
      // Request GPS permissions before starting
      final gpsOk = await GpsService.instance.requestPermissions();
      if (!gpsOk) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'Permissão de localização negada. Activa nas definições.')),
          );
          setState(() => _starting = false);
        }
        return;
      }

      // Insert shift into DB
      final turno = Turno(
        estafetaId: _estafetaCtrl.text.trim(),
        plataforma: _selectedPlatform,
        observacoes: _observacoesCtrl.text.trim().isEmpty
            ? null
            : _observacoesCtrl.text.trim(),
        inicio: DateTime.now(),
      );
      final id = await DatabaseHelper.instance.insertTurno(turno);
      final saved = turno.copyWith(id: id);

      // Start background GPS recording
      await GpsService.instance.start(id);

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => MainScreen(turno: saved)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro: $e')));
        setState(() => _starting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'FrictionLog',
                  style: TextStyle(
                    color: Color(0xFFE0E0E0),
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Iniciar turno de observação',
                  style:
                      TextStyle(color: Color(0xFF9E9E9E), fontSize: 14),
                ),
                const SizedBox(height: 36),

                // ID do estafeta
                const Text('ID do Estafeta',
                    style: TextStyle(
                        color: Color(0xFFBDBDBD), fontSize: 13)),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _estafetaCtrl,
                  style: const TextStyle(
                      color: Color(0xFFE0E0E0), fontSize: 18),
                  decoration: _inputDecoration('Ex: E-42'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Campo obrigatório'
                          : null,
                ),
                const SizedBox(height: 20),

                // Plataforma
                const Text('Plataforma',
                    style: TextStyle(
                        color: Color(0xFFBDBDBD), fontSize: 13)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: _selectedPlatform,
                  dropdownColor: const Color(0xFF1E1E1E),
                  style: const TextStyle(
                      color: Color(0xFFE0E0E0), fontSize: 17),
                  decoration: _inputDecoration(''),
                  items: _platforms
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedPlatform = v);
                  },
                ),
                const SizedBox(height: 20),

                // Observações (optional)
                const Text('Observações iniciais (opcional)',
                    style: TextStyle(
                        color: Color(0xFFBDBDBD), fontSize: 13)),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _observacoesCtrl,
                  style: const TextStyle(
                      color: Color(0xFFE0E0E0), fontSize: 16),
                  maxLines: 3,
                  decoration: _inputDecoration('Notas sobre o contexto…'),
                ),
                const Spacer(),

                // Start button
                SizedBox(
                  width: double.infinity,
                  height: 64,
                  child: ElevatedButton(
                    onPressed: _starting ? null : _startShift,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _starting
                        ? const CircularProgressIndicator(
                            color: Colors.white)
                        : const Text(
                            'Iniciar Turno',
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                const Center(
                  child: Text(
                    'O GPS inicia automaticamente.',
                    style:
                        TextStyle(color: Color(0xFF616161), fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF616161)),
      filled: true,
      fillColor: const Color(0xFF1E1E1E),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}
