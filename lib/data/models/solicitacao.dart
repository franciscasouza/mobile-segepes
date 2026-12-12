import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';
import 'json_helpers.dart';

@immutable
class TipoDocumento {
  const TipoDocumento({
    required this.id,
    required this.nome,
    required this.descricao,
    required this.exigeAnexoAluno,
    required this.prazoDiasPadrao,
  });

  factory TipoDocumento.fromJson(Map<String, dynamic> json) => TipoDocumento(
    id: (json['id'] as num).toInt(),
    nome: json['nome'] as String? ?? '',
    descricao: json['descricao'] as String?,
    // Só informativo: o app não tem upload.
    exigeAnexoAluno: json['exigeAnexoAluno'] as bool? ?? false,
    prazoDiasPadrao: inteiroOpcional(json['prazoDiasPadrao']),
  );

  final int id;
  final String nome;
  final String? descricao;
  final bool exigeAnexoAluno;
  final int? prazoDiasPadrao;

  @override
  String toString() => 'TipoDocumento(id: $id)';
}

@immutable
class SolicitacaoResumo {
  const SolicitacaoResumo({
    required this.id,
    required this.protocolo,
    required this.tipo,
    required this.status,
    required this.criadaEm,
    required this.atualizadaEm,
  });

  factory SolicitacaoResumo.fromJson(Map<String, dynamic> json) =>
      SolicitacaoResumo(
        id: (json['id'] as num).toInt(),
        protocolo: json['protocolo'] as String? ?? '',
        // `tipo` e `status` ficam como texto: valor novo nunca quebra a tela.
        tipo: json['tipo'] as String? ?? '',
        status: json['status'] as String? ?? '',
        criadaEm: parseInstante(json['criadaEm'] as String),
        atualizadaEm: instanteOpcional(json['atualizadaEm']),
      );

  final int id;
  final String protocolo;
  final String tipo;
  final String status;
  final DateTime criadaEm;
  final DateTime? atualizadaEm;

  @override
  String toString() => 'SolicitacaoResumo(id: $id)';
}

@immutable
class SolicitacaoDetalhe {
  const SolicitacaoDetalhe({
    required this.id,
    required this.protocolo,
    required this.tipo,
    required this.status,
    required this.descricao,
    required this.finalidade,
    required this.resposta,
    required this.criadaEm,
    required this.previstaPara,
    required this.podeCancelar,
    required this.podeEnviarMensagem,
    required this.temArquivo,
    required this.mensagens,
  });

  factory SolicitacaoDetalhe.fromJson(Map<String, dynamic> json) =>
      SolicitacaoDetalhe(
        id: (json['id'] as num).toInt(),
        protocolo: json['protocolo'] as String? ?? '',
        tipo: json['tipo'] as String? ?? '',
        status: json['status'] as String? ?? '',
        descricao: json['descricao'] as String? ?? '',
        finalidade: json['finalidade'] as String?,
        resposta: json['resposta'] as String?,
        criadaEm: parseInstante(json['criadaEm'] as String),
        previstaPara: instanteOpcional(json['previstaPara']),
        podeCancelar: json['podeCancelar'] as bool? ?? false,
        podeEnviarMensagem: json['podeEnviarMensagem'] as bool? ?? false,
        temArquivo: json['temArquivo'] as bool? ?? false,
        mensagens: listaDe(json['mensagens'], MensagemSolicitacao.fromJson),
      );

  final int id;
  final String protocolo;
  final String tipo;
  final String status;
  final String descricao;
  final String? finalidade;

  /// Texto da secretaria ao aluno; pode ser `null`.
  final String? resposta;
  final DateTime criadaEm;
  final DateTime? previstaPara;
  final bool podeCancelar;
  final bool podeEnviarMensagem;
  final bool temArquivo;

  /// Só as visíveis ao aluno, da mais antiga para a mais nova.
  final List<MensagemSolicitacao> mensagens;

  @override
  String toString() => 'SolicitacaoDetalhe(id: $id)';
}

@immutable
class MensagemSolicitacao {
  const MensagemSolicitacao({
    required this.autor,
    required this.texto,
    required this.em,
  });

  factory MensagemSolicitacao.fromJson(Map<String, dynamic> json) =>
      MensagemSolicitacao(
        // `"Você"` ou `"Secretaria"`, preservado como veio.
        autor: json['autor'] as String? ?? '',
        texto: json['texto'] as String? ?? '',
        em: parseInstante(json['em'] as String),
      );

  final String autor;
  final String texto;
  final DateTime em;

  @override
  String toString() => 'MensagemSolicitacao()';
}

@immutable
class NovaSolicitacao {
  const NovaSolicitacao({
    required this.descricao,
    this.tipo,
    this.finalidade,
    this.alunoTurmaId,
    this.tipoDocumentoSolicitacaoId,
  });

  final String? tipo;
  final String descricao;
  final String? finalidade;
  final int? alunoTurmaId;
  final int? tipoDocumentoSolicitacaoId;

  /// Omite os campos nulos.
  Map<String, dynamic> toJson() => {
    'tipo': ?tipo,
    'descricao': descricao,
    'finalidade': ?finalidade,
    'alunoTurmaId': ?alunoTurmaId,
    'tipoDocumentoSolicitacaoId': ?tipoDocumentoSolicitacaoId,
  };

  @override
  String toString() => 'NovaSolicitacao()';
}

const _statusRotulos = <String, String>{
  'Pendente': 'Pendente',
  'EmAnalise': 'Em análise',
  'Aprovada': 'Aprovada',
  'Concluida': 'Concluída',
  'Rejeitada': 'Rejeitada',
  'Cancelada': 'Cancelada',
  'AguardandoComplemento': 'Aguardando complemento',
  'EmProducao': 'Em produção',
  'Pronto': 'Pronto',
  'Entregue': 'Entregue',
  'Indeferido': 'Indeferido',
};

const _tipoRotulos = <String, String>{
  'SegundaViaDeclaracao': 'Segunda via de declaração',
  'HistoricoEscolarOficial': 'Histórico escolar oficial',
  'DeclaracaoEspecial': 'Declaração especial',
  'AtestadoConclusao': 'Atestado de conclusão',
  'Transferencia': 'Transferência',
  'TrancamentoMatricula': 'Trancamento de matrícula',
  'RevisaoNota': 'Revisão de nota',
  'JustificativaFalta': 'Justificativa de falta',
  'Outros': 'Outros',
};

/// Rótulo pt-BR do `status`; valor novo/desconhecido devolve o próprio texto.
String rotuloStatus(String status) => _statusRotulos[status] ?? status;

/// Rótulo pt-BR do `tipo`; valor novo/desconhecido devolve o próprio texto.
String rotuloTipoSolicitacao(String tipo) => _tipoRotulos[tipo] ?? tipo;
