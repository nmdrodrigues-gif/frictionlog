/// Represents a text note recorded during a shift.
class Nota {
  final int? id;
  final int turnoId;
  final int? pedidoId;
  final String? estado;
  final DateTime timestamp;
  final String texto;
  final double? latitude;
  final double? longitude;

  const Nota({
    this.id,
    required this.turnoId,
    this.pedidoId,
    this.estado,
    required this.timestamp,
    required this.texto,
    this.latitude,
    this.longitude,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'turno_id': turnoId,
      'pedido_id': pedidoId,
      'estado': estado,
      'timestamp': timestamp.toIso8601String(),
      'texto': texto,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  factory Nota.fromMap(Map<String, dynamic> map) {
    return Nota(
      id: map['id'] as int?,
      turnoId: map['turno_id'] as int,
      pedidoId: map['pedido_id'] as int?,
      estado: map['estado'] as String?,
      timestamp: DateTime.parse(map['timestamp'] as String),
      texto: map['texto'] as String,
      latitude: map['latitude'] != null ? (map['latitude'] as num).toDouble() : null,
      longitude: map['longitude'] != null ? (map['longitude'] as num).toDouble() : null,
    );
  }
}
