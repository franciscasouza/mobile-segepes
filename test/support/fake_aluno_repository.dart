import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_boletim.dart';
import 'package:segepes_app/data/models/aluno_turma.dart';
import 'package:segepes_app/data/repositories/aluno_repository.dart';

/// JSON de `test/fixtures/<nome>` (valores fictícios copiados do guia).
Map<String, dynamic> fixtureJson(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync())
        as Map<String, dynamic>;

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

  int turmasChamadas = 0;

  /// `alunoTurmaId` de cada chamada a [boletim], na ordem.
  final List<int?> boletimChamadas = [];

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
}
