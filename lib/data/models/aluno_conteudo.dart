import 'json_helpers.dart';

import 'package:flutter/foundation.dart';

@immutable
class ConteudoAula {
  const ConteudoAula({
    required this.data,
    required this.conteudo,
    required this.presenca,
  });

  factory ConteudoAula.fromJson(Map<String, dynamic> json) => ConteudoAula(
    data: dataCivil(json['data'] as String),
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
