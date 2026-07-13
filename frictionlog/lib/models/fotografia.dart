/// Represents a photo taken during a shift, associated with context metadata.
class Fotografia {
  final int? id;
  final int turnoId;
  final int? pedidoId;
  final String? estado;
  final DateTime timestamp;
  final double? latitude;
  final double? longitude;
  final String caminhoFicheiro;

  const Fotografia({
    this.id,
    required this.turnoId,
    this.pedidoId,
    this.estado,
    required this.timestamp,
    this.latitude,
    this.longitude,
    required this.caminhoFicheiro,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'turno_id': turnoId,
      'pedido_id': pedidoId,
      'estado': estado,
      'timestamp': timestamp.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'caminho_ficheiro': caminhoFicheiro,
    };
  }

  factory Fotografia.fromMap(Map<String, dynamic> map) {
    return Fotografia(
      id: map['id'] as int?,
      turnoId: map['turno_id'] as int,
      pedidoId: map['pedido_id'] as int?,
      estado: map['estado'] as String?,
      timestamp: DateTime.parse(map['timestamp'] as String),
      latitude: map['latitude'] != null ? (map['latitude'] as num).toDouble() : null,
      longitude: map['longitude'] != null ? (map['longitude'] as num).toDouble() : null,
      caminhoFicheiro: map['caminho_ficheiro'] as String,
    );
  }
}
