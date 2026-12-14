import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';
import 'json_helpers.dart';

/// Modelos das leituras do professor (`professor/**`, contrato
/// docs/API_APP_V1_PROFESSOR.md §3). Só exibição: nada aqui calcula
/// elegibilidade, bloqueio, situação, percentual ou pontos; tudo vem pronto do
/// servidor. Datas civis (`yyyy-MM-dd`) viram meia-noite local; instantes
/// (`geradoEm`) são lidos com o offset que vierem.

Map<String, dynamic> _mapa(Object? v) => v as Map<String, dynamic>;

/// Referência `{ id, nome }` (turma).
@immutable
class Referencia {
  const Referencia({required this.id, required this.nome});

  factory Referencia.fromJson(Map<String, dynamic> j) => Referencia(
    id: (j['id'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
  );

  final int id;
  final String nome;
}

/// Módulo da disciplina. [status]: `Planejado`, `Ativo`, `EmFechamento`,
/// `Fechado`, `Cancelado` (texto do servidor).
@immutable
class ModuloProfessor {
  const ModuloProfessor({
    required this.id,
    required this.nome,
    required this.status,
  });

  factory ModuloProfessor.fromJson(Map<String, dynamic> j) => ModuloProfessor(
    id: (j['id'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
    status: j['status'] as String? ?? '',
  );

  final int id;
  final String nome;
  final String status;
}

/// Período letivo. [status]: `Aberto`, `EmFechamento`, `Encerrado`.
@immutable
class PeriodoLetivo {
  const PeriodoLetivo({
    required this.id,
    required this.nome,
    required this.status,
    required this.inicio,
    required this.fim,
  });

  factory PeriodoLetivo.fromJson(Map<String, dynamic> j) => PeriodoLetivo(
    id: (j['id'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
    status: j['status'] as String? ?? '',
    inicio: dataCivilOpcional(j['inicio']),
    fim: dataCivilOpcional(j['fim']),
  );

  final int id;
  final String nome;
  final String status;
  final DateTime? inicio;
  final DateTime? fim;
}

/// Bloqueio da disciplina (período, fechamento ou pauta), com o texto pronto.
@immutable
class Bloqueio {
  const Bloqueio({
    required this.codigo,
    required this.mensagem,
    required this.orientacaoReabertura,
  });

  factory Bloqueio.fromJson(Map<String, dynamic> j) => Bloqueio(
    codigo: j['codigo'] as String? ?? '',
    mensagem: j['mensagem'] as String? ?? '',
    orientacaoReabertura: j['orientacaoReabertura'] as String?,
  );

  final String codigo;
  final String mensagem;
  final String? orientacaoReabertura;
}

Bloqueio? _bloqueio(Object? v) =>
    v == null ? null : Bloqueio.fromJson(_mapa(v));

/// Uma disciplina da lista (§3.1).
@immutable
class DisciplinaProfessor {
  const DisciplinaProfessor({
    required this.id,
    required this.nome,
    required this.turma,
    required this.curso,
    required this.modulo,
    required this.periodo,
    required this.totalAlunos,
    required this.bloqueio,
  });

  factory DisciplinaProfessor.fromJson(Map<String, dynamic> j) =>
      DisciplinaProfessor(
        id: (j['id'] as num).toInt(),
        nome: j['nome'] as String? ?? '',
        turma: Referencia.fromJson(_mapa(j['turma'])),
        curso: j['curso'] as String?,
        modulo: ModuloProfessor.fromJson(_mapa(j['modulo'])),
        periodo: PeriodoLetivo.fromJson(_mapa(j['periodo'])),
        totalAlunos: inteiroOpcional(j['totalAlunos']),
        bloqueio: _bloqueio(j['bloqueio']),
      );

  final int id;
  final String nome;
  final Referencia turma;
  final String? curso;
  final ModuloProfessor modulo;
  final PeriodoLetivo periodo;
  final int? totalAlunos;
  final Bloqueio? bloqueio;
}

/// `GET professor/disciplinas`.
@immutable
class DisciplinasProfessor {
  const DisciplinasProfessor({
    required this.geradoEm,
    required this.disciplinas,
  });

  factory DisciplinasProfessor.fromJson(Map<String, dynamic> j) =>
      DisciplinasProfessor(
        geradoEm: parseInstante(j['geradoEm'] as String),
        disciplinas: listaDe(j['disciplinas'], DisciplinaProfessor.fromJson),
      );

  final DateTime geradoEm;
  final List<DisciplinaProfessor> disciplinas;
}

/// Parâmetros de aprovação da disciplina (só exibição).
@immutable
class ParametrosDisciplina {
  const ParametrosDisciplina({
    required this.notaMaxima,
    required this.notaMinimaAprovacao,
    required this.frequenciaMinimaAprovacao,
  });

  factory ParametrosDisciplina.fromJson(Map<String, dynamic> j) =>
      ParametrosDisciplina(
        notaMaxima: numeroOpcional(j['notaMaxima']),
        notaMinimaAprovacao: numeroOpcional(j['notaMinimaAprovacao']),
        frequenciaMinimaAprovacao: numeroOpcional(
          j['frequenciaMinimaAprovacao'],
        ),
      );

  final double? notaMaxima;
  final double? notaMinimaAprovacao;
  final double? frequenciaMinimaAprovacao;
}

/// Limites vigentes do `sync` (usar estes, não constantes do app).
@immutable
class LimitesSincronizacao {
  const LimitesSincronizacao({
    required this.toleranciaDias,
    required this.maxOperacoesPorLote,
    required this.maxBytesPorLote,
  });

  factory LimitesSincronizacao.fromJson(Map<String, dynamic> j) =>
      LimitesSincronizacao(
        toleranciaDias: (j['toleranciaDias'] as num).toInt(),
        maxOperacoesPorLote: (j['maxOperacoesPorLote'] as num).toInt(),
        maxBytesPorLote: (j['maxBytesPorLote'] as num).toInt(),
      );

  final int toleranciaDias;
  final int maxOperacoesPorLote;
  final int maxBytesPorLote;
}

@immutable
class Etapa {
  const Etapa({
    required this.id,
    required this.numero,
    required this.nome,
    required this.dataInicio,
    required this.dataFim,
  });

  factory Etapa.fromJson(Map<String, dynamic> j) => Etapa(
    id: (j['id'] as num).toInt(),
    numero: inteiroOpcional(j['numero']),
    nome: j['nome'] as String? ?? '',
    dataInicio: dataCivilOpcional(j['dataInicio']),
    dataFim: dataCivilOpcional(j['dataFim']),
  );

  final int id;
  final int? numero;
  final String nome;
  final DateTime? dataInicio;
  final DateTime? dataFim;
}

/// Aluno do diário. [situacao] é o texto do servidor (`Cursando`,
/// `Transferido`...).
@immutable
class AlunoDiario {
  const AlunoDiario({
    required this.alunoDisciplinaId,
    required this.nome,
    required this.situacao,
    required this.entradaEm,
    required this.saidaEm,
    required this.dispensado,
    required this.fichaFechada,
  });

  factory AlunoDiario.fromJson(Map<String, dynamic> j) => AlunoDiario(
    alunoDisciplinaId: (j['alunoDisciplinaId'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
    situacao: j['situacao'] as String? ?? '',
    entradaEm: dataCivilOpcional(j['entradaEm']),
    saidaEm: dataCivilOpcional(j['saidaEm']),
    dispensado: j['dispensado'] as bool? ?? false,
    fichaFechada: j['fichaFechada'] as bool? ?? false,
  );

  final int alunoDisciplinaId;
  final String nome;
  final String situacao;
  final DateTime? entradaEm;
  final DateTime? saidaEm;
  final bool dispensado;
  final bool fichaFechada;
}

/// Valor de um horário (slot) da chamada.
enum Slot {
  presente('p'),
  falta('f'),
  faltaJustificada('fj'),
  vazio('vazio');

  const Slot(this.codigo);

  final String codigo;

  /// Código desconhecido conta como vazio (sem registro).
  static Slot deCodigo(Object? c) => switch (c) {
    'p' => Slot.presente,
    'f' => Slot.falta,
    'fj' => Slot.faltaJustificada,
    _ => Slot.vazio,
  };
}

@immutable
class RegistroChamada {
  const RegistroChamada({required this.alunoDisciplinaId, required this.slots});

  factory RegistroChamada.fromJson(Map<String, dynamic> j) => RegistroChamada(
    alunoDisciplinaId: (j['alunoDisciplinaId'] as num).toInt(),
    slots: List.unmodifiable(
      (j['slots'] as List<dynamic>? ?? const []).map(Slot.deCodigo),
    ),
  );

  final int alunoDisciplinaId;
  final List<Slot> slots;
}

/// Chamada de uma aula, como o servidor a vê (§3.2 e §3.3).
@immutable
class ChamadaAula {
  const ChamadaAula({
    required this.podeLancar,
    required this.motivoBloqueio,
    required this.elegiveis,
    required this.registros,
  });

  factory ChamadaAula.fromJson(Map<String, dynamic> j) => ChamadaAula(
    podeLancar: j['podeLancar'] as bool? ?? false,
    motivoBloqueio: j['motivoBloqueio'] as String?,
    elegiveis: inteirosDe(j['elegiveis']),
    registros: listaDe(j['registros'], RegistroChamada.fromJson),
  );

  final bool podeLancar;
  final String? motivoBloqueio;
  final List<int> elegiveis;
  final List<RegistroChamada> registros;

  /// Slots do aluno; sem registro = [quantidade] vezes `vazio` (§3.2).
  List<Slot> slotsDe(int alunoDisciplinaId, int quantidade) {
    for (final r in registros) {
      if (r.alunoDisciplinaId == alunoDisciplinaId) return r.slots;
    }
    return List.filled(quantidade, Slot.vazio);
  }
}

/// Aula da janela do pacote. [status]: `Pendente`, `Ministrada`,
/// `NaoMinistrada`, `Cancelada`, `DirecionadaAOutroFim`. [origem]:
/// `Regular`, `Reposicao`, `Complementacao`.
@immutable
class Aula {
  const Aula({
    required this.id,
    required this.data,
    required this.status,
    required this.origem,
    required this.quantidadeAulas,
    required this.conteudo,
    required this.chamada,
  });

  factory Aula.fromJson(Map<String, dynamic> j) => Aula(
    id: (j['id'] as num).toInt(),
    data: dataCivil(j['data'] as String),
    status: j['status'] as String? ?? '',
    origem: j['origem'] as String? ?? '',
    quantidadeAulas: (j['quantidadeAulas'] as num?)?.toInt() ?? 1,
    conteudo: j['conteudo'] as String?,
    chamada: ChamadaAula.fromJson(_mapa(j['chamada'])),
  );

  final int id;
  final DateTime data;
  final String status;
  final String origem;
  final int quantidadeAulas;
  final String? conteudo;
  final ChamadaAula chamada;

  bool get cancelada => status == 'Cancelada';
}

@immutable
class PendenciaFrequencia {
  const PendenciaFrequencia({
    required this.ano,
    required this.mes,
    required this.lancamentosFaltando,
  });

  factory PendenciaFrequencia.fromJson(Map<String, dynamic> j) =>
      PendenciaFrequencia(
        ano: (j['ano'] as num).toInt(),
        mes: (j['mes'] as num).toInt(),
        lancamentosFaltando: (j['lancamentosFaltando'] as num?)?.toInt() ?? 0,
      );

  final int ano;
  final int mes;
  final int lancamentosFaltando;
}

/// Nota lançada (inteira; legado fracionário já vem arredondado).
@immutable
class NotaLancada {
  const NotaLancada({
    required this.alunoDisciplinaId,
    required this.nota,
    required this.observacao,
  });

  factory NotaLancada.fromJson(Map<String, dynamic> j) => NotaLancada(
    alunoDisciplinaId: (j['alunoDisciplinaId'] as num).toInt(),
    nota: inteiroOpcional(j['nota']),
    observacao: j['observacao'] as String?,
  );

  final int alunoDisciplinaId;
  final int? nota;
  final String? observacao;
}

@immutable
class Avaliacao {
  const Avaliacao({
    required this.id,
    required this.versao,
    required this.titulo,
    required this.descricao,
    required this.tipo,
    required this.valor,
    required this.data,
    required this.etapaId,
    required this.permiteRecuperacao,
    required this.notaMinimaRecuperacao,
    required this.avaliacaoOrigemId,
    required this.recuperacaoFinalSistemica,
    required this.podeLancar,
    required this.motivoBloqueio,
    required this.elegiveis,
    required this.notas,
  });

  factory Avaliacao.fromJson(Map<String, dynamic> j) => Avaliacao(
    id: (j['id'] as num).toInt(),
    versao: j['versao'] as String? ?? '',
    titulo: j['titulo'] as String? ?? '',
    descricao: j['descricao'] as String?,
    tipo: j['tipo'] as String? ?? '',
    valor: numeroOpcional(j['valor']),
    data: dataCivilOpcional(j['data']),
    etapaId: inteiroOpcional(j['etapaId']),
    permiteRecuperacao: j['permiteRecuperacao'] as bool? ?? false,
    notaMinimaRecuperacao: numeroOpcional(j['notaMinimaRecuperacao']),
    avaliacaoOrigemId: inteiroOpcional(j['avaliacaoOrigemId']),
    recuperacaoFinalSistemica: j['recuperacaoFinalSistemica'] as bool? ?? false,
    podeLancar: j['podeLancar'] as bool? ?? false,
    motivoBloqueio: j['motivoBloqueio'] as String?,
    elegiveis: inteirosDe(j['elegiveis']),
    notas: listaDe(j['notas'], NotaLancada.fromJson),
  );

  final int id;
  final String versao;
  final String titulo;
  final String? descricao;
  final String tipo;
  final double? valor;
  final DateTime? data;
  final int? etapaId;
  final bool permiteRecuperacao;
  final double? notaMinimaRecuperacao;
  final int? avaliacaoOrigemId;
  final bool recuperacaoFinalSistemica;
  final bool podeLancar;
  final String? motivoBloqueio;
  final List<int> elegiveis;
  final List<NotaLancada> notas;

  bool get recuperacao => avaliacaoOrigemId != null;

  /// Nota do aluno; `null` = sem lançamento (nunca 0).
  NotaLancada? notaDe(int alunoDisciplinaId) {
    for (final n in notas) {
      if (n.alunoDisciplinaId == alunoDisciplinaId) return n;
    }
    return null;
  }
}

/// Identificação da disciplina dentro do pacote.
@immutable
class DisciplinaPacote {
  const DisciplinaPacote({
    required this.id,
    required this.nome,
    required this.turma,
    required this.modulo,
    required this.periodo,
  });

  factory DisciplinaPacote.fromJson(Map<String, dynamic> j) => DisciplinaPacote(
    id: (j['id'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
    turma: Referencia.fromJson(_mapa(j['turma'])),
    modulo: ModuloProfessor.fromJson(_mapa(j['modulo'])),
    periodo: PeriodoLetivo.fromJson(_mapa(j['periodo'])),
  );

  final int id;
  final String nome;
  final Referencia turma;
  final ModuloProfessor modulo;
  final PeriodoLetivo periodo;
}

/// `GET professor/disciplinas/{id}/pacote`: tudo da disciplina para
/// trabalhar offline (§3.2).
@immutable
class PacoteDisciplina {
  const PacoteDisciplina({
    required this.geradoEm,
    required this.disciplina,
    required this.bloqueio,
    required this.parametros,
    required this.sincronizacao,
    required this.etapas,
    required this.alunos,
    required this.aulas,
    required this.pendenciasFrequencia,
    required this.avaliacoes,
    required this.pontosDistribuidos,
  });

  factory PacoteDisciplina.fromJson(Map<String, dynamic> j) => PacoteDisciplina(
    geradoEm: parseInstante(j['geradoEm'] as String),
    disciplina: DisciplinaPacote.fromJson(_mapa(j['disciplina'])),
    bloqueio: _bloqueio(j['bloqueio']),
    parametros: ParametrosDisciplina.fromJson(_mapa(j['parametros'])),
    sincronizacao: LimitesSincronizacao.fromJson(_mapa(j['sincronizacao'])),
    etapas: listaDe(j['etapas'], Etapa.fromJson),
    alunos: listaDe(j['alunos'], AlunoDiario.fromJson),
    aulas: listaDe(j['aulas'], Aula.fromJson),
    pendenciasFrequencia: listaDe(
      j['pendenciasFrequencia'],
      PendenciaFrequencia.fromJson,
    ),
    avaliacoes: listaDe(j['avaliacoes'], Avaliacao.fromJson),
    pontosDistribuidos: numeroOpcional(j['pontosDistribuidos']),
  );

  final DateTime geradoEm;
  final DisciplinaPacote disciplina;
  final Bloqueio? bloqueio;
  final ParametrosDisciplina parametros;
  final LimitesSincronizacao sincronizacao;
  final List<Etapa> etapas;
  final List<AlunoDiario> alunos;
  final List<Aula> aulas;
  final List<PendenciaFrequencia> pendenciasFrequencia;
  final List<Avaliacao> avaliacoes;
  final double? pontosDistribuidos;

  AlunoDiario? aluno(int alunoDisciplinaId) {
    for (final a in alunos) {
      if (a.alunoDisciplinaId == alunoDisciplinaId) return a;
    }
    return null;
  }

  Aula? aula(int id) {
    for (final a in aulas) {
      if (a.id == id) return a;
    }
    return null;
  }

  Avaliacao? avaliacao(int id) {
    for (final a in avaliacoes) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// Nota de uma avaliação principal no boletim da disciplina.
@immutable
class NotaResultado {
  const NotaResultado({
    required this.avaliacaoId,
    required this.nota,
    required this.notaValida,
    required this.notaRecuperacao,
  });

  factory NotaResultado.fromJson(Map<String, dynamic> j) => NotaResultado(
    avaliacaoId: (j['avaliacaoId'] as num).toInt(),
    nota: inteiroOpcional(j['nota']),
    notaValida: inteiroOpcional(j['notaValida']),
    notaRecuperacao: inteiroOpcional(j['notaRecuperacao']),
  );

  final int avaliacaoId;
  final int? nota;
  final int? notaValida;
  final int? notaRecuperacao;
}

/// Linha do boletim da disciplina (§3.5), 100% calculada no servidor.
@immutable
class ResultadoAluno {
  const ResultadoAluno({
    required this.alunoDisciplinaId,
    required this.nome,
    required this.notaTotal,
    required this.notaFinal,
    required this.percentualFrequencia,
    required this.situacao,
    required this.notas,
  });

  factory ResultadoAluno.fromJson(Map<String, dynamic> j) => ResultadoAluno(
    alunoDisciplinaId: (j['alunoDisciplinaId'] as num).toInt(),
    nome: j['nome'] as String? ?? '',
    notaTotal: numeroOpcional(j['notaTotal']),
    notaFinal: numeroOpcional(j['notaFinal']),
    percentualFrequencia: numeroOpcional(j['percentualFrequencia']),
    situacao: j['situacao'] as String?,
    notas: listaDe(j['notas'], NotaResultado.fromJson),
  );

  final int alunoDisciplinaId;
  final String nome;
  final double? notaTotal;
  final double? notaFinal;
  final double? percentualFrequencia;
  final String? situacao;
  final List<NotaResultado> notas;
}

/// `GET professor/disciplinas/{id}/resultados`.
@immutable
class ResultadosDisciplina {
  const ResultadosDisciplina({
    required this.geradoEm,
    required this.parametros,
    required this.alunos,
  });

  factory ResultadosDisciplina.fromJson(Map<String, dynamic> j) =>
      ResultadosDisciplina(
        geradoEm: parseInstante(j['geradoEm'] as String),
        parametros: ParametrosDisciplina.fromJson(_mapa(j['parametros'])),
        alunos: listaDe(j['alunos'], ResultadoAluno.fromJson),
      );

  final DateTime geradoEm;
  final ParametrosDisciplina parametros;
  final List<ResultadoAluno> alunos;
}
