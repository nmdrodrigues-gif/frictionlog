/// Represents a work shift (turno) observed by the researcher.
class Turno {
  final int? id;
  final String estafetaId;
  final String plataforma;
  final String? observacoes;
  final DateTime inicio;
  final DateTime? fim;

  const Turno({
    this.id,
    required this.estafetaId,
    required this.plataforma,
    this.observacoes,
    required this.inicio,
    this.fim,
  });

  Turno copyWith({
    int? id,
    String? estafetaId,
    String? plataforma,
    String? observacoes,
    DateTime? inicio,
    DateTime? fim,
  }) {
    return Turno(
      id: id ?? this.id,
      estafetaId: estafetaId ?? this.estafetaId,
      plataforma: plataforma ?? this.plataforma,
      observacoes: observacoes ?? this.observacoes,
      inicio: inicio ?? this.inicio,
      fim: fim ?? this.fim,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'estafeta_id': estafetaId,
      'plataforma': plataforma,
      'observacoes': observacoes,
      'inicio': inicio.toIso8601String(),
      'fim': fim?.toIso8601String(),
    };
  }

  factory Turno.fromMap(Map<String, dynamic> map) {
    return Turno(
      id: map['id'] as int?,
      estafetaId: map['estafeta_id'] as String,
      plataforma: map['plataforma'] as String,
      observacoes: map['observacoes'] as String?,
      inicio: DateTime.parse(map['inicio'] as String),
      fim: map['fim'] != null ? DateTime.parse(map['fim'] as String) : null,
    );
  }
}
