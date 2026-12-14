import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/fila/fila_store.dart';
import 'package:segepes_app/data/fila/motor_da_fila.dart';
import 'package:segepes_app/data/fila/operacao.dart';
import 'package:segepes_app/data/fila/relogio_captura.dart';
import 'package:segepes_app/data/models/professor.dart';

import '../../support/fake_aluno_repository.dart' show fixtureJson;

class _Leitor implements LeitorMonotonico {
  LeituraMonotonica? leitura = (monotonicoMs: 1000, inicializacao: 'boot-1');

  @override
  Future<LeituraMonotonica?> ler() async => leitura;
}

class _Ambiente {
  _Ambiente() {
    relogio = RelogioCaptura(
      armazenamento: banco,
      leitor: leitor,
      agora: () => agora,
    );
    motor = MotorDaFila(
      store: FilaStore(banco),
      relogio: relogio,
      enviar: (ops) async {
        enviados.add(ops);
        final r = respostas.removeAt(0);
        if (r is Exception) throw r;
        return r is Object? Function(List<Map<String, Object?>>) ? r(ops) : r;
      },
      aoMudar: (_) {},
      aoTocarDisciplinas: tocadas.addAll,
      agora: () => agora,
      novoId: () {
        _seq++;
        return '00000000-0000-4000-8000-${_seq.toString().padLeft(12, '0')}';
      },
    );
  }

  final banco = InMemoryCacheStore();
  final leitor = _Leitor();
  late final RelogioCaptura relogio;
  late final MotorDaFila motor;
  final enviados = <List<Map<String, Object?>>>[];
  final respostas = <Object?>[];
  final tocadas = <int>{};
  DateTime agora = DateTime.utc(2026, 12, 14, 14);
  int _seq = 0;

  PacoteDisciplina get pacote =>
      PacoteDisciplina.fromJson(fixtureJson('professor_pacote.json'));
}

/// Resposta `200` com um resultado por operação do lote.
Object? Function(List<Map<String, Object?>>) _todos(
  String resultado, [
  Map<String, Object?> extra = const {},
]) =>
    (ops) => {
      'recebidoEm': '2026-12-14T15:00:00+00:00',
      'resultados': [
        for (final o in ops)
          {
            'operationId': o['operationId'],
            'tipo': o['tipo'],
            'resultado': resultado,
            ...extra,
          },
      ],
    };

Map<int, List<Slot>> _todosPresentes(Aula a) => {
  for (final id in a.chamada.elegiveis)
    id: List.filled(a.quantidadeAulas, Slot.presente),
};

Future<_Ambiente> _criar() async {
  final a = _Ambiente();
  await a.relogio.registrarHoraDoServidor(DateTime.utc(2026, 12, 14, 13));
  await a.motor.carregar('7:***.123.456-**');
  return a;
}

void main() {
  group('montagem', () {
    test('chamada leva todos os elegíveis, com a base do pacote', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      final slots = _todosPresentes(aula)
        ..[9002] = [Slot.faltaJustificada, Slot.falta];
      final op = await a.motor.registrarChamada(p, aula, slots);
      final envio = op.paraEnvio();
      expect(envio['tipo'], 'chamada');
      expect(envio['aulaId'], 7001);
      expect(envio['operationId'], hasLength(36));
      final alunos = envio['alunos']! as List;
      expect(alunos, hasLength(2));
      expect(alunos.first, {
        'alunoDisciplinaId': 9001,
        'slots': ['p', 'p'],
        'base': ['p', 'f'],
      });
      expect((alunos.last as Map)['slots'], ['fj', 'f']);
    });

    test('aluno sem registro vai com base null', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7002)!;
      final op = await a.motor.registrarChamada(p, aula, _todosPresentes(aula));
      final alunos = op.corpo['alunos'] as List;
      expect((alunos.first as Map)['base'], isNull);
    });

    test('o professor não cria falta justificada', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      final slots = _todosPresentes(aula)
        ..[9001] = [Slot.faltaJustificada, Slot.presente];
      expect(
        () => a.motor.registrarChamada(p, aula, slots),
        throwsArgumentError,
      );
    });

    test('chamada incompleta não entra na fila', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      final slots = _todosPresentes(aula)..remove(9002);
      expect(
        () => a.motor.registrarChamada(p, aula, slots),
        throwsArgumentError,
      );
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test('nova edição substitui a chamada ainda não enviada', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      final primeira = await a.motor.registrarChamada(
        p,
        aula,
        _todosPresentes(aula),
      );
      final segunda = await a.motor.registrarChamada(
        p,
        aula,
        _todosPresentes(aula)..[9001] = [Slot.falta, Slot.falta],
      );
      expect(a.motor.estado.operacoes, hasLength(1));
      expect(segunda.operationId, isNot(primeira.operationId));
    });

    test('conteúdo: vazio vira null, base obrigatória', () async {
      final a = await _criar();
      final p = a.pacote;
      final op = await a.motor.registrarConteudo(p, p.aula(7001)!, '   ');
      expect(op!.corpo, {
        'conteudo': null,
        'base': {'conteudo': 'Normalização, 3FN'},
      });
    });

    test('conteúdo igual à base não cria operação', () async {
      final a = await _criar();
      final p = a.pacote;
      final op = await a.motor.registrarConteudo(
        p,
        p.aula(7001)!,
        ' Normalização, 3FN ',
      );
      expect(op, isNull);
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test('notas: só quem mudou, com a base inteira do pacote', () async {
      final a = await _criar();
      final p = a.pacote;
      final av = p.avaliacao(4001)!;
      final op = await a.motor.registrarNotas(p, av, {9001: 24, 9002: 18});
      final notas = op!.corpo['notas'] as List;
      expect(notas, [
        {
          'alunoDisciplinaId': 9002,
          'nota': 18,
          'observacao': null,
          'base': {'nota': null, 'observacao': null},
        },
      ]);
    });

    test('notas da mesma avaliação se juntam enquanto não enviadas', () async {
      final a = await _criar();
      final p = a.pacote;
      final av = p.avaliacao(4001)!;
      await a.motor.registrarNotas(p, av, {9002: 18});
      await a.motor.registrarNotas(p, av, {9001: 20});
      expect(a.motor.estado.operacoes, hasLength(1));
      final notas = a.motor.estado.operacoes.single.corpo['notas'] as List;
      expect(notas.map((n) => (n as Map)['alunoDisciplinaId']), {9002, 9001});
      final daUm = notas.firstWhere(
        (n) => (n as Map)['alunoDisciplinaId'] == 9001,
      ) as Map;
      expect(daUm['observacao'], 'Entregou atrasado');
      expect(daUm['base'], {'nota': 24, 'observacao': 'Entregou atrasado'});
    });

    test('nota acima do valor é recusada no aparelho', () async {
      final a = await _criar();
      final p = a.pacote;
      expect(
        () => a.motor.registrarNotas(p, p.avaliacao(4001)!, {9002: 31}),
        throwsArgumentError,
      );
    });
  });

  group('envio', () {
    test('aceito sai da fila e vira a base da próxima edição', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      await a.motor.registrarChamada(p, aula, _todosPresentes(aula));
      a.respostas.add(_todos('aceito'));
      await a.motor.sincronizar();
      expect(a.motor.estado.operacoes, isEmpty);
      expect(a.tocadas, {301});
      // O pacote ainda é o antigo: a base agora é o valor confirmado.
      expect(a.motor.baseChamada(p, aula, 9001), ['p', 'p']);
      expect(a.motor.slotsExibidos(p, aula, 9001), [
        Slot.presente,
        Slot.presente,
      ]);
    });

    test('ja_aplicado também sai da fila', () async {
      final a = await _criar();
      final p = a.pacote;
      await a.motor.registrarConteudo(p, p.aula(7001)!, 'Outro');
      a.respostas.add(_todos('ja_aplicado'));
      await a.motor.sincronizar();
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test('sem conexão: volta a pendente com o MESMO operationId', () async {
      final a = await _criar();
      final p = a.pacote;
      final op = await a.motor.registrarConteudo(p, p.aula(7001)!, 'Outro');
      a.respostas.add(
        const AppException(code: AppErrorCode.offline, message: ''),
      );
      await a.motor.sincronizar();
      final o = a.motor.estado.operacoes.single;
      expect(o.estado, EstadoOperacao.pendente);
      expect(o.operationId, op!.operationId);
      expect(a.motor.estado.proximaTentativa, isNotNull);

      // Dentro do recuo, não reenvia; forçando ("Enviar agora"), sim.
      await a.motor.sincronizar();
      expect(a.enviados, hasLength(1));
      a.respostas.add(_todos('ja_aplicado'));
      await a.motor.sincronizar(forcar: true);
      expect(a.enviados, hasLength(2));
      expect(a.enviados.last.single['operationId'], op.operationId);
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test('erro transitório (OCUPADO) mantém na fila', () async {
      final a = await _criar();
      final p = a.pacote;
      await a.motor.registrarConteudo(p, p.aula(7001)!, 'Outro');
      a.respostas.add(_todos('erro', {'codigo': 'OCUPADO'}));
      await a.motor.sincronizar();
      expect(a.motor.estado.operacoes.single.estado, EstadoOperacao.pendente);
    });

    test('recusado é definitivo até o professor descartar', () async {
      final a = await _criar();
      final p = a.pacote;
      final aula = p.aula(7001)!;
      await a.motor.registrarChamada(p, aula, _todosPresentes(aula));
      a.respostas.add(
        _todos('recusado', {
          'codigo': 'CHAMADA_INCOMPLETA',
          'mensagem': 'Faltam alunos.',
          'detalhes': {
            'faltantes': [9009],
          },
        }),
      );
      await a.motor.sincronizar();
      final o = a.motor.estado.operacoes.single;
      expect(o.estado, EstadoOperacao.recusado);
      expect(o.codigo, 'CHAMADA_INCOMPLETA');
      expect(o.detalhes, {
        'faltantes': [9009],
      });
      // Não reenvia.
      await a.motor.sincronizar(forcar: true);
      expect(a.enviados, hasLength(1));
      await a.motor.descartar(o.operationId);
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test(
      'conflito na chamada: "manter o meu" cria operação nova com base = atual',
      () async {
        final a = await _criar();
        final p = a.pacote;
        final aula = p.aula(7001)!;
        final op = await a.motor.registrarChamada(
          p,
          aula,
          _todosPresentes(aula),
        );
        a.respostas.add(
          _todos('conflito', {
            'itens': [
              {
                'alunoDisciplinaId': 9001,
                'resultado': 'conflito',
                'atual': {
                  'slots': ['f', 'f'],
                },
              },
            ],
          }),
        );
        await a.motor.sincronizar();
        expect(a.motor.estado.operacoes.single.estado, EstadoOperacao.conflito);

        await a.motor.manterOMeu(op.operationId);
        final nova = a.motor.estado.operacoes.single;
        expect(nova.operationId, isNot(op.operationId));
        expect(nova.estado, EstadoOperacao.pendente);
        final alunos = nova.corpo['alunos'] as List;
        expect((alunos.first as Map)['base'], ['f', 'f']);
        // Quem não estava em conflito mantém a base anterior.
        expect((alunos.last as Map)['base'], ['fj', 'p']);
        expect((alunos.first as Map)['slots'], ['p', 'p']);
      },
    );

    test(
      'conflito: "usar o do servidor" descarta e pede pacote novo',
      () async {
        final a = await _criar();
        final p = a.pacote;
        final op = await a.motor.registrarConteudo(p, p.aula(7001)!, 'Meu');
        a.respostas.add(
          _todos('conflito', {
            'atual': {'conteudo': 'Do site'},
          }),
        );
        await a.motor.sincronizar();
        a.tocadas.clear();
        await a.motor.usarDoServidor(op!.operationId);
        expect(a.motor.estado.operacoes, isEmpty);
        expect(a.tocadas, {301});
      },
    );

    test(
      'conteúdo em conflito: "manter o meu" usa o atual como base',
      () async {
        final a = await _criar();
        final p = a.pacote;
        final op = await a.motor.registrarConteudo(p, p.aula(7001)!, 'Meu');
        a.respostas.add(
          _todos('conflito', {
            'atual': {'conteudo': null},
          }),
        );
        await a.motor.sincronizar();
        await a.motor.manterOMeu(op!.operationId);
        expect(a.motor.estado.operacoes.single.corpo, {
          'conteudo': 'Meu',
          'base': {'conteudo': null},
        });
      },
    );

    test('nota parcial: aceitos saem, o conflito fica para decisão', () async {
      final a = await _criar();
      final p = a.pacote;
      final av = p.avaliacao(4001)!;
      final op = await a.motor.registrarNotas(p, av, {9001: 20, 9002: 18});
      a.respostas.add(
        (List<Map<String, Object?>> ops) => {
          'recebidoEm': '2026-12-14T15:00:00+00:00',
          'resultados': [
            {
              'operationId': op!.operationId,
              'tipo': 'nota',
              'resultado': 'parcial',
              'itens': [
                {'alunoDisciplinaId': 9001, 'resultado': 'aceito'},
                {
                  'alunoDisciplinaId': 9002,
                  'resultado': 'conflito',
                  'atual': {'nota': 15, 'observacao': null},
                },
              ],
            },
          ],
        },
      );
      await a.motor.sincronizar();
      final o = a.motor.estado.operacoes.single;
      expect(o.estado, EstadoOperacao.conflito);
      expect(
        (o.corpo['notas'] as List).map((n) => (n as Map)['alunoDisciplinaId']),
        [9002],
      );
      expect(a.motor.notaExibida(p, av, 9001), 20);

      await a.motor.manterOMeu(o.operationId, alunoId: 9002);
      final nova = a.motor.estado.operacoes.single;
      expect((nova.corpo['notas'] as List).single, {
        'alunoDisciplinaId': 9002,
        'nota': 18,
        'observacao': null,
        'base': {'nota': 15, 'observacao': null},
      });
    });

    test(
      'lote malformado (400) é dividido; o item culpado vira recusado',
      () async {
        final a = await _criar();
        final p = a.pacote;
        await a.motor.registrarConteudo(p, p.aula(7001)!, 'Um');
        await a.motor.registrarConteudo(p, p.aula(7002)!, 'Dois');
        a.respostas
          ..add(
            const AppException(
              code: AppErrorCode.requisicaoInvalida,
              message: '',
            ),
          )
          ..add(
            const AppException(
              code: AppErrorCode.requisicaoInvalida,
              message: '',
            ),
          )
          ..add(_todos('aceito'));
        await a.motor.sincronizar();
        expect(a.enviados.map((l) => l.length), [2, 1, 1]);
        final sobra = a.motor.estado.operacoes.single;
        expect(sobra.estado, EstadoOperacao.recusado);
        expect(sobra.codigo, 'REQUISICAO_INVALIDA');
      },
    );

    test('no máximo 25 operações por lote, um lote de cada vez', () async {
      final a = await _criar();
      final p = a.pacote;
      final base = p.aula(7001)!;
      for (var i = 0; i < 30; i++) {
        final aula = Aula(
          id: 10000 + i,
          data: base.data,
          status: base.status,
          origem: base.origem,
          quantidadeAulas: base.quantidadeAulas,
          conteudo: null,
          chamada: base.chamada,
        );
        await a.motor.registrarConteudo(p, aula, 'Aula $i');
      }
      a.respostas
        ..add(_todos('aceito'))
        ..add(_todos('aceito'));
      await a.motor.sincronizar();
      expect(a.enviados.map((l) => l.length), [25, 5]);
      expect(a.motor.estado.operacoes, isEmpty);
    });

    test('ao carregar, item que ficou "enviando" volta a pendente', () async {
      final a = await _criar();
      final p = a.pacote;
      await a.motor.registrarConteudo(p, p.aula(7001)!, 'Um');
      final store = FilaStore(a.banco);
      final ops = await store.ler('7:***.123.456-**');
      await store.gravar('7:***.123.456-**', [
        ops.single.copyWith(estado: EstadoOperacao.enviando),
      ]);
      await a.motor.carregar('7:***.123.456-**');
      expect(a.motor.estado.operacoes.single.estado, EstadoOperacao.pendente);
    });

    test('a fila é de cada dono', () async {
      final a = await _criar();
      final p = a.pacote;
      await a.motor.registrarConteudo(p, p.aula(7001)!, 'Um');
      await a.motor.carregar('7:outra-pessoa');
      expect(a.motor.estado.operacoes, isEmpty);
    });
  });

  group('relógio de captura', () {
    test('mesmo boot: servidor + monotônico, com o decorrido', () async {
      final a = await _criar();
      a.leitor.leitura = (monotonicoMs: 61000, inicializacao: 'boot-1');
      final c = await a.relogio.capturar();
      expect(c.fonte, 'servidor+monotonico');
      expect(c.decorridoMs, 60000);
      expect(c.servidorEm, DateTime.utc(2026, 12, 14, 13));
      expect(c.toJson()['servidorEm'], '2026-12-14T13:00:00+00:00');
      expect(c.toJson()['aparelhoEm'], isNotNull);
    });

    test('depois de reiniciar: fonte aparelho, ainda com servidorEm', () async {
      final a = await _criar();
      a.leitor.leitura = (monotonicoMs: 500, inicializacao: 'boot-2');
      final c = await a.relogio.capturar();
      expect(c.fonte, 'aparelho');
      expect(c.decorridoMs, isNull);
      expect(c.toJson().containsKey('decorridoMs'), isFalse);
      expect(c.toJson()['servidorEm'], '2026-12-14T13:00:00+00:00');
    });

    test(
      'sem hora do servidor guardada: aparelho, servidorEm nunca null',
      () async {
        final a = _Ambiente();
        final c = await a.relogio.capturar();
        expect(c.fonte, 'aparelho');
        expect(c.toJson()['servidorEm'], isNotNull);
      },
    );

    test('instante com offset', () {
      expect(
        instanteComOffset(DateTime.utc(2026, 12, 14, 13, 0, 5)),
        '2026-12-14T13:00:05+00:00',
      );
    });
  });
}
