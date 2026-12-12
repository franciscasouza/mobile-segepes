import 'package:flutter/foundation.dart';

@immutable
class HorarioItem {
  const HorarioItem({
    required this.diaSemana,
    required this.diaSemanaNome,
    required this.hora,
    required this.nomeDisciplina,
  });

  factory HorarioItem.fromJson(Map<String, dynamic> json) => HorarioItem(
    diaSemana: (json['diaSemana'] as num).toInt(),
    diaSemanaNome: json['diaSemanaNome'] as String? ?? '',
    hora: json['hora'] as String? ?? '',
    nomeDisciplina: json['nomeDisciplina'] as String? ?? '',
  );

  /// 0 = domingo ... 6 = sábado. A tela localiza a partir do número.
  final int diaSemana;

  /// Texto do servidor; a tela não o usa.
  final String diaSemanaNome;

  /// `HH:mm`.
  final String hora;
  final String nomeDisciplina;

  @override
  String toString() => 'HorarioItem(diaSemana: $diaSemana, hora: $hora)';
}
