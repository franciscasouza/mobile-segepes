import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/professor.dart';

import '../../support/fake_aluno_repository.dart' show fixtureJson;

void main() {
  group('DisciplinasProfessor', () {
    test('lê a lista com bloqueio e curso nulo', () {
      final l = DisciplinasProfessor.fromJson(
        fixtureJson('professor_disciplinas.json'),
      );
      expect(l.geradoEm, DateTime.utc(2026, 12, 14, 13));
      expect(l.disciplinas, hasLength(2));
      final a = l.disciplinas.first;
      expect(a.id, 301);
      expect(a.turma.nome, 'Turma Exemplo A');
      expect(a.modulo.status, 'Ativo');
      expect(a.periodo.inicio, DateTime(2026, 8, 1));
      expect(a.bloqueio, isNull);
      final b = l.disciplinas.last;
      expect(b.curso, isNull);
      expect(b.bloqueio!.codigo, 'PAUTA_OFICIAL_CONGELADA');
      expect(b.bloqueio!.orientacaoReabertura, isNotNull);
    });
  });

  group('PacoteDisciplina', () {
    late PacoteDisciplina p;
    setUp(
      () => p = PacoteDisciplina.fromJson(fixtureJson('professor_pacote.json')),
    );

    test('lê limites, parâmetros, alunos, aulas e avaliações', () {
      expect(p.sincronizacao.toleranciaDias, 7);
      expect(p.sincronizacao.maxOperacoesPorLote, 100);
      expect(p.parametros.notaMaxima, 100);
      expect(p.alunos, hasLength(3));
      expect(p.aluno(9002)!.entradaEm, DateTime(2026, 9, 10));
      expect(p.aluno(9003)!.saidaEm, DateTime(2026, 11, 5));
      expect(p.aulas.map((a) => a.id), [7001, 7002]);
      expect(p.pendenciasFrequencia.single.mes, 11);
      expect(p.pontosDistribuidos, 30);
    });

    test('datas civis ficam no dia certo, sem fuso', () {
      final aula = p.aula(7001)!;
      expect(aula.data, DateTime(2026, 12, 10));
    });

    test('slots: registro do servidor e, sem registro, tudo vazio', () {
      final aula = p.aula(7001)!;
      expect(aula.chamada.slotsDe(9001, 2), [Slot.presente, Slot.falta]);
      expect(aula.chamada.slotsDe(9002, 2), [
        Slot.faltaJustificada,
        Slot.presente,
      ]);
      expect(aula.chamada.slotsDe(9003, 2), [Slot.vazio, Slot.vazio]);
      expect(p.aula(7002)!.chamada.slotsDe(9001, 1), [Slot.vazio]);
    });

    test('código de slot desconhecido conta como vazio', () {
      expect(Slot.deCodigo('x'), Slot.vazio);
      expect(Slot.deCodigo(null), Slot.vazio);
    });

    test('nota ausente é null (nunca 0) e a versão é texto opaco', () {
      final a = p.avaliacao(4001)!;
      expect(a.notaDe(9001)!.nota, 24);
      expect(a.notaDe(9002), isNull);
      expect(a.versao, hasLength(64));
      expect(a.recuperacao, isFalse);
    });

    test('bloqueio da chamada vem como código', () {
      final c = p.aula(7002)!.chamada;
      expect(c.podeLancar, isFalse);
      expect(c.motivoBloqueio, 'MES_ANTERIOR_PENDENTE');
    });
  });

  test('ResultadosDisciplina mantém nulos como nulos', () {
    final r = ResultadosDisciplina.fromJson(
      fixtureJson('professor_resultados.json'),
    );
    expect(r.alunos.first.situacao, 'Recuperação');
    expect(r.alunos.last.notaTotal, isNull);
    expect(r.alunos.last.percentualFrequencia, isNull);
    expect(r.alunos.last.situacao, isNull);
  });
}
