import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';
import 'json_helpers.dart';

/// Boletim como o servidor devolveu. O app não calcula nada: nota total,
/// situações e percentuais são exibidos como chegam; nulo nunca vira 0.
@immutable
class Boletim {
  const Boletim({
    required this.alunoTurmaId,
    required this.nomeTurma,
    required this.anoLetivo,
    required this.situacaoFinal,
    required this.notaTotal,
    required this.frequenciaGeral,
    required this.notaMinimaAprovacao,
    required this.frequenciaMinimaAprovacao,
    required this.geradoEm,
    required this.disciplinas,
  });

  factory Boletim.fromJson(Map<String, dynamic> json) => Boletim(
    alunoTurmaId: (json['alunoTurmaId'] as num).toInt(),
    nomeTurma: json['nomeTurma'] as String? ?? '',
    anoLetivo: json['anoLetivo'] as String? ?? '',
    situacaoFinal: json['situacaoFinal'] as String? ?? '',
    notaTotal: numeroOpcional(json['notaTotal']),
    frequenciaGeral: numeroOpcional(json['frequenciaGeral']),
    notaMinimaAprovacao: (json['notaMinimaAprovacao'] as num).toDouble(),
    frequenciaMinimaAprovacao: (json['frequenciaMinimaAprovacao'] as num)
        .toDouble(),
    geradoEm: parseInstante(json['geradoEm'] as String),
    disciplinas: listaDe(json['disciplinas'], DisciplinaBoletim.fromJson),
  );

  final int alunoTurmaId;
  final String nomeTurma;
  final String anoLetivo;

  /// Texto do servidor, exibido como veio.
  final String situacaoFinal;

  /// Soma das notas finais (não é média). Nulo sem disciplina avaliável.
  final double? notaTotal;
  final double? frequenciaGeral;
  final double notaMinimaAprovacao;
  final double frequenciaMinimaAprovacao;

  /// Instante em UTC.
  final DateTime geradoEm;
  final List<DisciplinaBoletim> disciplinas;

  @override
  String toString() => 'Boletim(alunoTurmaId: $alunoTurmaId)';
}

@immutable
class DisciplinaBoletim {
  const DisciplinaBoletim({
    required this.alunoDisciplinaId,
    required this.nomeDisciplina,
    required this.nomeModulo,
    required this.cargaHoraria,
    required this.dispensado,
    required this.situacao,
    required this.notaFinal,
    required this.notaRecuperacao,
    required this.notaFinalComRecuperacao,
    required this.etapas,
  });

  factory DisciplinaBoletim.fromJson(Map<String, dynamic> json) =>
      DisciplinaBoletim(
        alunoDisciplinaId: (json['alunoDisciplinaId'] as num).toInt(),
        nomeDisciplina: json['nomeDisciplina'] as String? ?? '',
        nomeModulo: json['nomeModulo'] as String? ?? '',
        cargaHoraria: json['cargaHoraria'] as num?,
        dispensado: json['dispensado'] as bool? ?? false,
        // Texto tolerante: `Concluido`, `Ainda nao cursada` ou valor novo.
        situacao: json['situacao'] as String? ?? '',
        notaFinal: numeroOpcional(json['notaFinal']),
        notaRecuperacao: numeroOpcional(json['notaRecuperacao']),
        notaFinalComRecuperacao: numeroOpcional(
          json['notaFinalComRecuperacao'],
        ),
        etapas: json['etapas'] == null
            ? null
            : listaDe(json['etapas'], EtapaNota.fromJson),
      );

  /// `0` = linha da grade sem registro do aluno (não é disciplina real).
  final int alunoDisciplinaId;
  final String nomeDisciplina;
  final String nomeModulo;
  final num? cargaHoraria;
  final bool dispensado;
  final String situacao;
  final double? notaFinal;
  final double? notaRecuperacao;
  final double? notaFinalComRecuperacao;
  final List<EtapaNota>? etapas;

  /// Só disciplina real, não dispensada e já cursada abre a tela de
  /// conteúdos. "Ainda nao cursada" (módulo planejado) não abre nem quando
  /// já existe o registro do aluno (id > 0).
  bool get temConteudo =>
      alunoDisciplinaId > 0 &&
      !dispensado &&
      situacao.trim().toLowerCase() != 'ainda nao cursada';

  @override
  String toString() =>
      'DisciplinaBoletim(alunoDisciplinaId: $alunoDisciplinaId)';
}

@immutable
class EtapaNota {
  const EtapaNota({
    required this.nomeEtapa,
    required this.numeroEtapa,
    required this.nota,
  });

  factory EtapaNota.fromJson(Map<String, dynamic> json) => EtapaNota(
    nomeEtapa: json['nomeEtapa'] as String? ?? '',
    numeroEtapa: (json['numeroEtapa'] as num).toInt(),
    nota: numeroOpcional(json['nota']),
  );

  final String nomeEtapa;
  final int numeroEtapa;
  final double? nota;

  @override
  String toString() => 'EtapaNota(numeroEtapa: $numeroEtapa)';
}
