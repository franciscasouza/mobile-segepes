import 'package:flutter/foundation.dart';

@immutable
class TurmaAluno {
  const TurmaAluno({
    required this.alunoTurmaId,
    required this.nomeTurma,
    required this.curso,
    required this.periodoLetivo,
    required this.situacao,
    required this.ativa,
  });

  factory TurmaAluno.fromJson(Map<String, dynamic> json) => TurmaAluno(
    alunoTurmaId: (json['alunoTurmaId'] as num).toInt(),
    nomeTurma: json['nomeTurma'] as String? ?? '',
    curso: json['curso'] as String? ?? '',
    periodoLetivo: json['periodoLetivo'] as String? ?? '',
    // `situacao` fica como texto: valor desconhecido nunca quebra a tela.
    situacao: json['situacao'] as String? ?? '',
    ativa: json['ativa'] as bool? ?? false,
  );

  final int alunoTurmaId;
  final String nomeTurma;
  final String curso;
  final String periodoLetivo;
  final String situacao;
  final bool ativa;

  @override
  String toString() => 'TurmaAluno(alunoTurmaId: $alunoTurmaId)';
}
