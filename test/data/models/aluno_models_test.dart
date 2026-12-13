import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/aluno_boletim.dart';
import 'package:segepes_app/data/models/aluno_carteirinha.dart';
import 'package:segepes_app/data/models/aluno_conteudo.dart';
import 'package:segepes_app/data/models/aluno_frequencia.dart';
import 'package:segepes_app/data/models/aluno_horario.dart';
import 'package:segepes_app/data/models/aluno_turma.dart';

Map<String, dynamic> fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('TurmaAluno', () {
    test('lê os campos do guia (valores fictícios)', () {
      final t = TurmaAluno.fromJson({
        'alunoTurmaId': 1201,
        'nomeTurma': 'Turma Exemplo A',
        'curso': 'Curso Exemplo',
        'periodoLetivo': '2026/2',
        'situacao': 'Cursando',
        'ativa': true,
      });
      expect(t.alunoTurmaId, 1201);
      expect(t.nomeTurma, 'Turma Exemplo A');
      expect(t.curso, 'Curso Exemplo');
      expect(t.periodoLetivo, '2026/2');
      expect(t.situacao, 'Cursando');
      expect(t.ativa, isTrue);
    });

    test('situacao desconhecida é aceita como texto', () {
      final t = TurmaAluno.fromJson({
        'alunoTurmaId': 1,
        'nomeTurma': 'T',
        'curso': 'C',
        'periodoLetivo': 'P',
        'situacao': 'SituacaoFutura',
        'ativa': false,
      });
      expect(t.situacao, 'SituacaoFutura');
      expect(t.ativa, isFalse);
    });
  });

  group('Boletim', () {
    late Boletim b;
    setUp(() => b = Boletim.fromJson(fixture('boletim.json')));

    test('cabeçalho: soma das notas e situação como vieram', () {
      expect(b.alunoTurmaId, 1201);
      expect(b.nomeTurma, 'Turma Exemplo A');
      expect(b.anoLetivo, '2026');
      expect(b.situacaoFinal, 'Parcial');
      expect(b.notaTotal, 143.5);
      expect(b.frequenciaGeral, 90.25);
      expect(b.notaMinimaAprovacao, 60);
      expect(b.frequenciaMinimaAprovacao, 75);
      expect(b.disciplinas, hasLength(4));
    });

    test('geradoEm é UTC e preserva o instante', () {
      expect(b.geradoEm.isUtc, isTrue);
      expect(b.geradoEm, DateTime.utc(2026, 12, 12, 13, 20));
    });

    test('5001 tem conteúdo e 2 etapas', () {
      final d = b.disciplinas.firstWhere((d) => d.alunoDisciplinaId == 5001);
      expect(d.temConteudo, isTrue);
      expect(d.nomeDisciplina, 'Matemática Exemplo');
      expect(d.nomeModulo, 'Módulo I');
      expect(d.cargaHoraria, 80);
      expect(d.situacao, 'Concluido');
      expect(d.notaFinal, 78.5);
      expect(d.notaRecuperacao, isNull);
      expect(d.notaFinalComRecuperacao, 78.5);
      expect(d.etapas, hasLength(2));
      expect(d.etapas![0].nomeEtapa, '1ª Etapa');
      expect(d.etapas![0].numeroEtapa, 1);
      expect(d.etapas![0].nota, 38.0);
      expect(d.etapas![1].nota, 40.5);
    });

    test('5003 dispensada: notas e etapas nulas, sem conteúdo', () {
      final d = b.disciplinas.firstWhere((d) => d.alunoDisciplinaId == 5003);
      expect(d.dispensado, isTrue);
      expect(d.situacao, 'Dispensado');
      expect(d.notaFinal, isNull);
      expect(d.notaRecuperacao, isNull);
      expect(d.notaFinalComRecuperacao, isNull);
      expect(d.etapas, isNull);
      expect(d.temConteudo, isFalse);
    });

    test('alunoDisciplinaId 0 ("Ainda nao cursada") não tem conteúdo', () {
      final d = b.disciplinas.firstWhere((d) => d.alunoDisciplinaId == 0);
      expect(d.situacao, 'Ainda nao cursada');
      expect(d.dispensado, isFalse);
      expect(d.temConteudo, isFalse);
    });

    test('"Ainda nao cursada" com id real (módulo planejado) não tem '
        'conteúdo', () {
      for (final situacao in ['Ainda nao cursada', 'AINDA NAO CURSADA']) {
        final json = fixture('boletim.json')
          ..['disciplinas'] = [
            {
              'alunoDisciplinaId': 6001,
              'nomeDisciplina': 'D',
              'nomeModulo': 'M',
              'cargaHoraria': 40,
              'dispensado': false,
              'situacao': situacao,
              'notaFinal': null,
              'notaRecuperacao': null,
              'notaFinalComRecuperacao': null,
              'etapas': null,
            },
          ];
        expect(
          Boletim.fromJson(json).disciplinas.single.temConteudo,
          isFalse,
          reason: situacao,
        );
      }
    });

    test('nenhum nulo vira zero (dispensada e "Ainda nao cursada")', () {
      for (final d in b.disciplinas.where(
        (d) => d.dispensado || d.alunoDisciplinaId == 0,
      )) {
        expect(d.notaFinal, isNull, reason: d.situacao);
        expect(d.notaRecuperacao, isNull, reason: d.situacao);
        expect(d.notaFinalComRecuperacao, isNull, reason: d.situacao);
        expect(d.etapas, isNull, reason: d.situacao);
      }
    });

    test(
      'notaTotal, frequenciaGeral e nota de etapa nulos continuam nulos',
      () {
        final json = fixture('boletim.json')
          ..['notaTotal'] = null
          ..['frequenciaGeral'] = null
          ..['situacaoFinal'] = 'Sem disciplinas'
          ..['disciplinas'] = [
            {
              'alunoDisciplinaId': 7,
              'nomeDisciplina': 'D',
              'nomeModulo': 'M',
              'cargaHoraria': null,
              'dispensado': false,
              'situacao': 'Em andamento',
              'notaFinal': null,
              'notaRecuperacao': null,
              'notaFinalComRecuperacao': null,
              'etapas': [
                {'nomeEtapa': '1ª Etapa', 'numeroEtapa': 1, 'nota': null},
              ],
            },
          ];
        final x = Boletim.fromJson(json);
        expect(x.notaTotal, isNull);
        expect(x.frequenciaGeral, isNull);
        expect(x.disciplinas.single.cargaHoraria, isNull);
        expect(x.disciplinas.single.etapas!.single.nota, isNull);
        expect(x.disciplinas.single.temConteudo, isTrue);
      },
    );

    test('situações desconhecidas passam como texto', () {
      final json = fixture('boletim.json')..['situacaoFinal'] = 'Algo Novo';
      expect(Boletim.fromJson(json).situacaoFinal, 'Algo Novo');
    });

    test('toString não expõe nome nem nota', () {
      expect(b.toString(), isNot(contains('Turma Exemplo')));
      expect(b.toString(), isNot(contains('143')));
      expect(b.disciplinas.first.toString(), isNot(contains('Matem')));
    });
  });

  group('Frequencia', () {
    final json = <String, dynamic>{
      'alunoTurmaId': 1201,
      'frequenciaGeral': 90.25,
      'frequenciaMinimaAprovacao': 75,
      'geradoEm': '2026-12-12T13:20:00+00:00',
      'disciplinas': [
        {
          'alunoDisciplinaId': 5001,
          'nomeDisciplina': 'Matemática Exemplo',
          'totalAulas': 40,
          'totalFaltas': 4,
          'percentualFrequencia': 90.0,
          'dispensado': false,
        },
        {
          'alunoDisciplinaId': 5003,
          'nomeDisciplina': 'Artes Exemplo',
          'totalAulas': null,
          'totalFaltas': null,
          'percentualFrequencia': null,
          'dispensado': true,
        },
      ],
    };

    test('lê totais e percentuais', () {
      final f = Frequencia.fromJson(json);
      expect(f.alunoTurmaId, 1201);
      expect(f.frequenciaGeral, 90.25);
      expect(f.frequenciaMinimaAprovacao, 75);
      expect(f.geradoEm.isUtc, isTrue);
      expect(f.geradoEm, DateTime.utc(2026, 12, 12, 13, 20));
      final d = f.disciplinas.first;
      expect(d.totalAulas, 40);
      expect(d.totalFaltas, 4);
      expect(d.percentualFrequencia, 90.0);
      expect(d.dispensado, isFalse);
    });

    test('dispensada: totais e percentual continuam nulos, nunca 0', () {
      final d = Frequencia.fromJson(json).disciplinas[1];
      expect(d.dispensado, isTrue);
      expect(d.totalAulas, isNull);
      expect(d.totalFaltas, isNull);
      expect(d.percentualFrequencia, isNull);
    });

    test('frequenciaGeral nula é aceita', () {
      final f = Frequencia.fromJson({...json, 'frequenciaGeral': null});
      expect(f.frequenciaGeral, isNull);
    });
  });

  group('HorarioItem', () {
    test('lê campos e mantém o número do dia', () {
      final h = HorarioItem.fromJson({
        'diaSemana': 1,
        'diaSemanaNome': 'Segunda-Feira',
        'hora': '08:00',
        'nomeDisciplina': 'Matemática Exemplo',
      });
      expect(h.diaSemana, 1);
      expect(h.diaSemanaNome, 'Segunda-Feira');
      expect(h.hora, '08:00');
      expect(h.nomeDisciplina, 'Matemática Exemplo');
    });
  });

  group('ConteudoAula', () {
    test('data é só data, sem conversão de fuso', () {
      final c = ConteudoAula.fromJson({
        'data': '2026-12-01',
        'conteudo': 'Equações',
        'presenca': 'Presente',
      });
      expect(c.data.isUtc, isFalse);
      expect(c.data.year, 2026);
      expect(c.data.month, 12);
      expect(c.data.day, 1);
      expect(c.data.hour, 0);
      expect(c.conteudo, 'Equações');
      expect(c.presenca, 'Presente');
    });

    test('data com parte de hora ignora a hora e o deslocamento', () {
      final c = ConteudoAula.fromJson({
        'data': '2026-12-01T00:00:00-03:00',
        'conteudo': null,
        'presenca': 'Indefinido',
      });
      expect(c.data.isUtc, isFalse);
      expect(c.data.day, 1);
      expect(c.data.hour, 0);
    });

    test('conteudo nulo e presenca desconhecida são aceitos', () {
      final c = ConteudoAula.fromJson({
        'data': '2026-11-30',
        'conteudo': null,
        'presenca': 'PresencaFutura',
      });
      expect(c.conteudo, isNull);
      expect(c.presenca, 'PresencaFutura');
    });

    test('data malformada obrigatória lança FormatException', () {
      expect(
        () => ConteudoAula.fromJson({
          'data': 'ontem',
          'conteudo': null,
          'presenca': 'Presente',
        }),
        throwsFormatException,
      );
    });
  });

  group('Carteirinha', () {
    test('emitidaEm com -03:00 é o instante correto', () {
      final c = Carteirinha.fromJson(fixture('carteirinha.json'));
      expect(c.nome, 'Aluno Exemplo');
      expect(c.matricula, '2026000123');
      expect(c.nomeInstituicao, 'Instituição Exemplo');
      expect(c.curso, 'Curso Técnico Exemplo');
      expect(c.turma, 'Turma Exemplo A');
      expect(
        c.urlValidacao,
        'https://exemplo.invalid/carteirinha/validar/TOKEN-EXEMPLO',
      );
      expect(c.emitidaEm, DateTime.utc(2026, 3, 2, 12));
      expect(c.expiraEm, DateTime.utc(2027, 1, 1, 2, 59, 59));
    });

    test('emitidaEm nulo é aceito (o servidor o declara anulável)', () {
      final c = Carteirinha.fromJson(
        fixture('carteirinha.json')..['emitidaEm'] = null,
      );
      expect(c.emitidaEm, isNull);
    });

    test('CPF eventual no JSON não é lido nem aparece no toString', () {
      final c = Carteirinha.fromJson(
        fixture('carteirinha.json')..['cpf'] = '000.000.000-00',
      );
      expect(c.toString(), isNot(contains('000')));
      expect(c.toString(), isNot(contains('Aluno')));
    });

    test('expiraEm nulo é aceito', () {
      final c = Carteirinha.fromJson(
        fixture('carteirinha.json')..['expiraEm'] = null,
      );
      expect(c.expiraEm, isNull);
    });

    test('expiraEm malformado (opcional) vira nulo', () {
      final c = Carteirinha.fromJson(
        fixture('carteirinha.json')..['expiraEm'] = 'lixo',
      );
      expect(c.expiraEm, isNull);
    });

    test('toString não expõe nome nem matrícula', () {
      final c = Carteirinha.fromJson(fixture('carteirinha.json'));
      expect(c.toString(), isNot(contains('Aluno Exemplo')));
      expect(c.toString(), isNot(contains('2026000123')));
      expect(c.toString(), isNot(contains('TOKEN-EXEMPLO')));
    });
  });
}
