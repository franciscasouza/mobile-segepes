import 'package:flutter/foundation.dart';

@immutable
class ConteudoAula {
  const ConteudoAula({
    required this.data,
    required this.conteudo,
    required this.presenca,
  });

  factory ConteudoAula.fromJson(Map<String, dynamic> json) => ConteudoAula(
    data: _dataSemFuso(json['data'] as String),
    conteudo: json['conteudo'] as String?,
    // Texto tolerante: Presente, Falta, FaltaJustificada, Indefinido ou outro.
    presenca: json['presenca'] as String? ?? '',
  );

  /// Só data (`yyyy-MM-dd`), à meia-noite local, sem conversão de fuso.
  final DateTime data;

  /// `null` quando o professor não descreveu a aula.
  final String? conteudo;
  final String presenca;

  @override
  String toString() => 'ConteudoAula(presenca: $presenca)';
}

/// Lê só a parte `yyyy-MM-dd` (ignora hora e deslocamento, se vierem) e
/// devolve a data local sem `toLocal`/`toUtc`. Malformada lança
/// `FormatException`.
DateTime _dataSemFuso(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m == null) throw FormatException('Data inválida', s);
  final ano = int.parse(m[1]!);
  final mes = int.parse(m[2]!);
  final dia = int.parse(m[3]!);
  final d = DateTime(ano, mes, dia);
  if (d.year != ano || d.month != mes || d.day != dia) {
    throw FormatException('Data inválida', s);
  }
  return d;
}
