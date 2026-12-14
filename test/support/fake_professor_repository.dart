import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/professor.dart';
import 'package:segepes_app/data/repositories/professor_repository.dart';

import 'fake_aluno_repository.dart' show carregado, fixtureJson;

/// Repositório do professor sem rede: devolve as fixtures `professor_*.json`
/// (dados fictícios). Cada leitura pode ser trocada no teste.
class FakeProfessorRepository extends Fake implements ProfessorRepository {
  Future<Loaded<DisciplinasProfessor>> Function() aoBuscarDisciplinas =
      () async => carregado(
        DisciplinasProfessor.fromJson(
          fixtureJson('professor_disciplinas.json'),
        ),
      );

  Future<Loaded<PacoteDisciplina>> Function(int id) aoBuscarPacote =
      (_) async => carregado(
        PacoteDisciplina.fromJson(fixtureJson('professor_pacote.json')),
      );

  Future<Loaded<ResultadosDisciplina>> Function(int id) aoBuscarResultados =
      (_) async => carregado(
        ResultadosDisciplina.fromJson(fixtureJson('professor_resultados.json')),
      );

  final List<int> pacotesPedidos = [];
  int resultadosChamadas = 0;

  @override
  Future<Loaded<DisciplinasProfessor>> disciplinas() => aoBuscarDisciplinas();

  @override
  Future<Loaded<PacoteDisciplina>> pacote(int disciplinaId) {
    pacotesPedidos.add(disciplinaId);
    return aoBuscarPacote(disciplinaId);
  }

  @override
  Future<Loaded<ResultadosDisciplina>> resultados(int disciplinaId) {
    resultadosChamadas++;
    return aoBuscarResultados(disciplinaId);
  }
}

/// Cópia da lista com outras disciplinas (para testes).
extension CopiaDisciplinas on Loaded<DisciplinasProfessor> {
  Loaded<DisciplinasProfessor> copyComDisciplinas(
    List<DisciplinaProfessor> disciplinas,
  ) => Loaded(
    data: DisciplinasProfessor(
      geradoEm: data.geradoEm,
      disciplinas: disciplinas,
    ),
    fetchedAt: fetchedAt,
    antigo: antigo,
  );
}
