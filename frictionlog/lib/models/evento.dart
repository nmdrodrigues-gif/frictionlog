/// Represents a state-change event recorded during a shift.
class Evento {
  final int? id;
  final int turnoId;
  final int? pedidoId;
  final DateTime timestamp;
  final double? latitude;
  final double? longitude;
  final double? precisaoGps;
  final String? estadoAnterior;
  final String estadoAtual;

  const Evento({
    this.id,
    required this.turnoId,
    this.pedidoId,
    required this.timestamp,
    this.latitude,
    this.longitude,
    this.precisaoGps,
    this.estadoAnterior,
    required this.estadoAtual,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'turno_id': turnoId,
      'pedido_id': pedidoId,
      'timestamp': timestamp.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'precisao_gps': precisaoGps,
      'estado_anterior': estadoAnterior,
      'estado_atual': estadoAtual,
    };
  }

  factory Evento.fromMap(Map<String, dynamic> map) {
    return Evento(
      id: map['id'] as int?,
      turnoId: map['turno_id'] as int,
      pedidoId: map['pedido_id'] as int?,
      timestamp: DateTime.parse(map['timestamp'] as String),
      latitude: map['latitude'] != null ? (map['latitude'] as num).toDouble() : null,
      longitude: map['longitude'] != null ? (map['longitude'] as num).toDouble() : null,
      precisaoGps: map['precisao_gps'] != null ? (map['precisao_gps'] as num).toDouble() : null,
      estadoAnterior: map['estado_anterior'] as String?,
      estadoAtual: map['estado_atual'] as String,
    );
  }
}
