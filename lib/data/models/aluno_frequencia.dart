import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';
import 'json_helpers.dart';

@immutable
class Frequencia {
  const Frequencia({
    required this.alunoTurmaId,
    required this.frequenciaGeral,
    required this.frequenciaMinimaAprovacao,
    required this.geradoEm,
    required this.disciplinas,
  });

  factory Frequencia.fromJson(Map<String, dynamic> json) => Frequencia(
    alunoTurmaId: (json['alunoTurmaId'] as num).toInt(),
    frequenciaGeral: numeroOpcional(json['frequenciaGeral']),
    frequenciaMinimaAprovacao: (json['frequenciaMinimaAprovacao'] as num)
        .toDouble(),
    geradoEm: parseInstante(json['geradoEm'] as String),
    disciplinas: listaDe(json['disciplinas'], FrequenciaDisciplina.fromJson),
  );

  final int alunoTurmaId;
  final double? frequenciaGeral;
  final double frequenciaMinimaAprovacao;

  /// Instante em UTC.
  final DateTime geradoEm;
  final List<FrequenciaDisciplina> disciplinas;

  @override
  String toString() => 'Frequencia(alunoTurmaId: $alunoTurmaId)';
}

@immutable
class FrequenciaDisciplina {
  const FrequenciaDisciplina({
    required this.alunoDisciplinaId,
    required this.nomeDisciplina,
    required this.totalAulas,
    required this.totalFaltas,
    required this.percentualFrequencia,
    required this.dispensado,
  });

  factory FrequenciaDisciplina.fromJson(Map<String, dynamic> json) =>
      FrequenciaDisciplina(
        alunoDisciplinaId: (json['alunoDisciplinaId'] as num).toInt(),
        nomeDisciplina: json['nomeDisciplina'] as String? ?? '',
        totalAulas: inteiroOpcional(json['totalAulas']),
        totalFaltas: inteiroOpcional(json['totalFaltas']),
        percentualFrequencia: numeroOpcional(json['percentualFrequencia']),
        dispensado: json['dispensado'] as bool? ?? false,
      );

  final int alunoDisciplinaId;
  final String nomeDisciplina;

  /// Nulos (dispensada, "Ainda nao cursada") nunca viram 0.
  final int? totalAulas;
  final int? totalFaltas;
  final double? percentualFrequencia;
  final bool dispensado;

  @override
  String toString() =>
      'FrequenciaDisciplina(alunoDisciplinaId: $alunoDisciplinaId)';
}
