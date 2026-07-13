/// Represents a single delivery order (pedido) within a shift.
class Pedido {
  final int? id;
  final int turnoId;
  final int numero;
  final DateTime inicio;
  final DateTime? fim;
  final double? valor;
  final int rejeicoes;

  const Pedido({
    this.id,
    required this.turnoId,
    required this.numero,
    required this.inicio,
    this.fim,
    this.valor,
    this.rejeicoes = 0,
  });

  Pedido copyWith({
    int? id,
    int? turnoId,
    int? numero,
    DateTime? inicio,
    DateTime? fim,
    double? valor,
    int? rejeicoes,
    bool clearValor = false,
  }) {
    return Pedido(
      id: id ?? this.id,
      turnoId: turnoId ?? this.turnoId,
      numero: numero ?? this.numero,
      inicio: inicio ?? this.inicio,
      fim: fim ?? this.fim,
      valor: clearValor ? null : (valor ?? this.valor),
      rejeicoes: rejeicoes ?? this.rejeicoes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'turno_id': turnoId,
      'numero': numero,
      'inicio': inicio.toIso8601String(),
      'fim': fim?.toIso8601String(),
      'valor': valor,
      'rejeicoes': rejeicoes,
    };
  }

  factory Pedido.fromMap(Map<String, dynamic> map) {
    return Pedido(
      id: map['id'] as int?,
      turnoId: map['turno_id'] as int,
      numero: map['numero'] as int,
      inicio: DateTime.parse(map['inicio'] as String),
      fim: map['fim'] != null ? DateTime.parse(map['fim'] as String) : null,
      valor: map['valor'] != null ? (map['valor'] as num).toDouble() : null,
      rejeicoes: map['rejeicoes'] as int? ?? 0,
    );
  }
}
