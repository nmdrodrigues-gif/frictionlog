/// Represents a single GPS track point recorded continuously during a shift.
class GpsPoint {
  final int? id;
  final int turnoId;
  final DateTime timestamp;
  final double latitude;
  final double longitude;
  final double? precisao;
  final double? altitude;
  final double? velocidade;

  const GpsPoint({
    this.id,
    required this.turnoId,
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    this.precisao,
    this.altitude,
    this.velocidade,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'turno_id': turnoId,
      'timestamp': timestamp.toIso8601String(),
      'latitude': latitude,
      'longitude': longitude,
      'precisao': precisao,
      'altitude': altitude,
      'velocidade': velocidade,
    };
  }

  factory GpsPoint.fromMap(Map<String, dynamic> map) {
    return GpsPoint(
      id: map['id'] as int?,
      turnoId: map['turno_id'] as int,
      timestamp: DateTime.parse(map['timestamp'] as String),
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      precisao: map['precisao'] != null ? (map['precisao'] as num).toDouble() : null,
      altitude: map['altitude'] != null ? (map['altitude'] as num).toDouble() : null,
      velocidade: map['velocidade'] != null ? (map['velocidade'] as num).toDouble() : null,
    );
  }
}
