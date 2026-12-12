import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_boletim.dart';
import 'package:segepes_app/data/models/aluno_carteirinha.dart';
import 'package:segepes_app/data/models/aluno_conteudo.dart';
import 'package:segepes_app/data/models/aluno_frequencia.dart';
import 'package:segepes_app/data/models/aluno_horario.dart';
import 'package:segepes_app/data/models/aluno_turma.dart';
import 'package:segepes_app/data/models/solicitacao.dart';
import 'package:segepes_app/data/repositories/aluno_repository.dart';

/// JSON de `test/fixtures/<nome>` (valores fictícios copiados do guia).
Map<String, dynamic> fixtureJson(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync())
        as Map<String, dynamic>;

/// Lista JSON (`[...]`) de `test/fixtures/<nome>`, como mapas.
List<Map<String, dynamic>> fixtureLista(String nome) =>
    (jsonDecode(File('test/fixtures/$nome').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();

/// [Loaded] de teste: por padrão dado novo (não antigo) gravado em 2026-12-12
/// 13:30 UTC.
Loaded<T> carregado<T>(T data, {bool antigo = false, DateTime? em}) => Loaded(
  data: data,
  fetchedAt: em ?? DateTime.utc(2026, 12, 12, 13, 30),
  antigo: antigo,
);

TurmaAluno turmaDeTeste(
  int id, {
  String nome = 'Turma Exemplo A',
  String periodo = '2026/2',
  bool ativa = true,
}) => TurmaAluno(
  alunoTurmaId: id,
  nomeTurma: nome,
  curso: 'Curso Exemplo',
  periodoLetivo: periodo,
  situacao: ativa ? 'Cursando' : 'Concluído',
  ativa: ativa,
);

/// Repositório falso do aluno: cada leitura delega a um callback que o teste
/// troca; as chamadas ficam registradas. Só implementa o que as telas já
/// usam (as demais leituras caem em `noSuchMethod`).
class FakeAlunoRepository extends Fake implements AlunoRepository {
  FakeAlunoRepository({
    List<TurmaAluno>? turmas,
    Future<Loaded<Boletim>> Function(int? alunoTurmaId)? aoBuscarBoletim,
  }) : aoBuscarTurmas = (() async => carregado(turmas ?? [turmaDeTeste(1201)])),
       aoBuscarBoletim =
           aoBuscarBoletim ??
           ((_) async =>
               carregado(Boletim.fromJson(fixtureJson('boletim.json'))));

  Future<Loaded<List<TurmaAluno>>> Function() aoBuscarTurmas;
  Future<Loaded<Boletim>> Function(int? alunoTurmaId) aoBuscarBoletim;

  Future<Loaded<Frequencia>> Function(int? alunoTurmaId) aoBuscarFrequencia = (
    _,
  ) async => carregado(Frequencia.fromJson(fixtureJson('frequencia.json')));
  Future<Loaded<List<HorarioItem>>> Function(int? alunoTurmaId)
  aoBuscarHorario = (_) async => carregado(
    fixtureLista('horario.json').map(HorarioItem.fromJson).toList(),
  );
  Future<Loaded<List<ConteudoAula>>> Function(
    int alunoDisciplinaId,
    int? alunoTurmaId,
  )
  aoBuscarConteudos = (_, _) async => carregado(
    fixtureLista('conteudos.json').map(ConteudoAula.fromJson).toList(),
  );

  Future<Loaded<Carteirinha>> Function(int? alunoTurmaId) aoBuscarCarteirinha =
      (_) async =>
          carregado(Carteirinha.fromJson(fixtureJson('carteirinha.json')));
  Future<Uint8List> Function() aoBuscarFoto = () async => Uint8List(0);

  int turmasChamadas = 0;

  /// `alunoTurmaId` de cada chamada a [boletim], na ordem.
  final List<int?> boletimChamadas = [];

  /// `alunoTurmaId` de cada chamada a [frequencia] e a [horario], na ordem.
  final List<int?> frequenciaChamadas = [];
  final List<int?> horarioChamadas = [];

  /// `(alunoDisciplinaId, alunoTurmaId)` de cada chamada a [conteudos].
  final List<(int, int?)> conteudosChamadas = [];

  /// `alunoTurmaId` de cada chamada a [carteirinha] (a rota pode EMITIR).
  final List<int?> carteirinhaChamadas = [];

  int fotoChamadas = 0;

  // Solicitações (sem cache): cada operação delega a um callback do teste.
  Future<List<TipoDocumento>> Function() aoBuscarTipos = () async => [];
  Future<List<SolicitacaoResumo>> Function() aoBuscarSolicitacoes = () async =>
      [];
  Future<SolicitacaoResumo> Function(NovaSolicitacao n) aoCriarSolicitacao = (
    _,
  ) async => throw StateError('aoCriarSolicitacao não definido');
  Future<SolicitacaoDetalhe> Function(int id) aoBuscarSolicitacao = (_) async =>
      SolicitacaoDetalhe.fromJson(fixtureJson('solicitacao_detalhe.json'));
  Future<void> Function(int id, String texto) aoEnviarMensagem = (
    _,
    _,
  ) async {};
  Future<void> Function(int id) aoCancelar = (_) async {};
  Future<File> Function(int id) aoBaixar = (id) async =>
      File('/tmp/solicitacao_teste_$id.pdf');

  int tiposChamadas = 0;
  int solicitacoesChamadas = 0;

  /// Corpo (`toJson`) de cada criação, na ordem.
  final List<Map<String, dynamic>> criarChamadas = [];
  final List<int> detalheChamadas = [];
  final List<(int, String)> mensagensEnviadas = [];
  final List<int> cancelamentos = [];
  final List<int> baixarChamadas = [];

  @override
  Future<Loaded<List<TurmaAluno>>> turmas() {
    turmasChamadas++;
    return aoBuscarTurmas();
  }

  @override
  Future<Loaded<Boletim>> boletim({int? alunoTurmaId}) {
    boletimChamadas.add(alunoTurmaId);
    return aoBuscarBoletim(alunoTurmaId);
  }

  @override
  Future<Loaded<Frequencia>> frequencia({int? alunoTurmaId}) {
    frequenciaChamadas.add(alunoTurmaId);
    return aoBuscarFrequencia(alunoTurmaId);
  }

  @override
  Future<Loaded<List<HorarioItem>>> horario({int? alunoTurmaId}) {
    horarioChamadas.add(alunoTurmaId);
    return aoBuscarHorario(alunoTurmaId);
  }

  @override
  Future<Loaded<List<ConteudoAula>>> conteudos(
    int alunoDisciplinaId, {
    int? alunoTurmaId,
  }) {
    conteudosChamadas.add((alunoDisciplinaId, alunoTurmaId));
    return aoBuscarConteudos(alunoDisciplinaId, alunoTurmaId);
  }

  @override
  Future<Loaded<Carteirinha>> carteirinha({int? alunoTurmaId}) {
    carteirinhaChamadas.add(alunoTurmaId);
    return aoBuscarCarteirinha(alunoTurmaId);
  }

  @override
  Future<Uint8List> foto() {
    fotoChamadas++;
    return aoBuscarFoto();
  }

  @override
  Future<List<TipoDocumento>> tiposDocumento() {
    tiposChamadas++;
    return aoBuscarTipos();
  }

  @override
  Future<List<SolicitacaoResumo>> solicitacoes() {
    solicitacoesChamadas++;
    return aoBuscarSolicitacoes();
  }

  @override
  Future<SolicitacaoResumo> criarSolicitacao(NovaSolicitacao n) {
    criarChamadas.add(n.toJson());
    return aoCriarSolicitacao(n);
  }

  @override
  Future<SolicitacaoDetalhe> solicitacao(int id) {
    detalheChamadas.add(id);
    return aoBuscarSolicitacao(id);
  }

  @override
  Future<void> enviarMensagem(int id, String texto) {
    mensagensEnviadas.add((id, texto));
    return aoEnviarMensagem(id, texto);
  }

  @override
  Future<void> cancelarSolicitacao(int id) {
    cancelamentos.add(id);
    return aoCancelar(id);
  }

  @override
  Future<File> baixarArquivo(int id) {
    baixarChamadas.add(id);
    return aoBaixar(id);
  }
}
