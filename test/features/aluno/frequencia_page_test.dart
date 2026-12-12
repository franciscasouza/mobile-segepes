import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_frequencia.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/aluno/frequencia/frequencia_page.dart';
import 'package:segepes_app/features/aluno/frequencia/frequencia_providers.dart';

import '../../support/abrir_tela_aluno.dart';
import '../../support/fake_aluno_repository.dart';

Frequencia _frequencia([void Function(Map<String, dynamic>)? ajustar]) {
  final json = fixtureJson('frequencia.json');
  ajustar?.call(json);
  return Frequencia.fromJson(json);
}

Future<ProviderContainer> _abrir(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  bool assentar = true,
}) => abrirTelaAluno(
  tester,
  repo,
  cascaDeAba(const FrequenciaPage()),
  assentar: assentar,
);

/// Linha de uma disciplina, pela posição na lista (ids podem se repetir).
Finder _linha(int indice) => find.byKey(ValueKey('frequencia-$indice'));

Finder _valor(int indice, String chave) =>
    find.descendant(of: _linha(indice), matching: find.byKey(ValueKey(chave)));

String _texto(WidgetTester tester, Finder f) => tester
    .widget<Text>(find.descendant(of: f, matching: find.byType(Text)).last)
    .data!;

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('mostra frequência geral e mínima exigida como vieram', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('frequencia-geral')),
        matching: find.text('90,3%'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('frequencia-minima')),
        matching: find.text('75,0%'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('frequenciaGeral nula mostra — (nunca 0)', (tester) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async =>
          carregado(_frequencia((j) => j['frequenciaGeral'] = null));
    await _abrir(tester, repo);

    final geral = find.byKey(const ValueKey('frequencia-geral'));
    expect(
      find.descendant(of: geral, matching: find.text('—')),
      findsOneWidget,
    );
    for (final t in textosDe(tester, geral)) {
      expect(zeroIsolado.hasMatch(t), isFalse, reason: t);
    }
    // A mínima segue como o servidor mandou.
    expect(find.text('75,0%'), findsOneWidget);
  });

  testWidgets('disciplina mostra aulas, faltas e percentual do servidor', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('Matemática Exemplo'), findsOneWidget);
    expect(_texto(tester, _valor(0, 'aulas')), '40');
    expect(_texto(tester, _valor(0, 'faltas')), '4');
    expect(_texto(tester, _valor(0, 'percentual')), '90,0%');
  });

  testWidgets('zero verdadeiro de faltas aparece como 0 (não —)', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(_texto(tester, _valor(1, 'faltas')), '0');
    expect(_texto(tester, _valor(1, 'aulas')), '36');
    expect(_texto(tester, _valor(1, 'percentual')), '100,0%');
  });

  testWidgets('disciplina dispensada mostra — em aulas, faltas e percentual', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    for (final chave in ['aulas', 'faltas', 'percentual']) {
      expect(_texto(tester, _valor(2, chave)), '—', reason: chave);
    }
    for (final t in textosDe(tester, _linha(2))) {
      expect(zeroIsolado.hasMatch(t), isFalse, reason: t);
    }
  });

  testWidgets('dispensada nunca mostra número, mesmo que o servidor mande', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async => carregado(
        _frequencia((j) {
          final d = (j['disciplinas'] as List)[2] as Map<String, dynamic>;
          d['totalAulas'] = 20;
          d['totalFaltas'] = 2;
          d['percentualFrequencia'] = 90;
        }),
      );
    await _abrir(tester, repo);

    for (final chave in ['aulas', 'faltas', 'percentual']) {
      expect(_texto(tester, _valor(2, chave)), '—', reason: chave);
    }
  });

  testWidgets('linha sem registro (id 0) mostra — e nenhum 0', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    for (final chave in ['aulas', 'faltas', 'percentual']) {
      expect(_texto(tester, _valor(3, chave)), '—', reason: chave);
    }
    for (final t in textosDe(tester, _linha(3))) {
      expect(zeroIsolado.hasMatch(t), isFalse, reason: t);
    }
  });

  testWidgets('geradoEm (UTC) aparece no fuso do aparelho', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    final local = DateTime.utc(2026, 12, 12, 13, 20).toLocal();
    String d2(int n) => n.toString().padLeft(2, '0');
    final esperado =
        '${d2(local.day)}/${d2(local.month)}/${local.year} '
        '${d2(local.hour)}:${d2(local.minute)}';
    expect(find.textContaining('Gerado em $esperado'), findsOneWidget);
  });

  testWidgets('não calcula nada: números inconsistentes aparecem como vieram', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async => carregado(
        _frequencia((j) {
          final d = (j['disciplinas'] as List).first as Map<String, dynamic>;
          d['totalAulas'] = 10;
          d['totalFaltas'] = 9;
          d['percentualFrequencia'] = 42.5;
          j['frequenciaGeral'] = 12.5;
        }),
      );
    await _abrir(tester, repo);

    expect(_texto(tester, _valor(0, 'percentual')), '42,5%');
    expect(find.text('12,5%'), findsOneWidget);
  });

  testWidgets('dado novo não mostra o aviso de dado antigo', (tester) async {
    await _abrir(tester, FakeAlunoRepository());
    expect(find.byType(OfflineBadge), findsNothing);
  });

  testWidgets('dado antigo mostra o OfflineBadge com o fetchedAt original', (
    tester,
  ) async {
    final gravado = DateTime.utc(2026, 12, 10, 8, 5);
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async =>
          carregado(_frequencia(), antigo: true, em: gravado);
    await _abrir(tester, repo);

    expect(find.byType(OfflineBadge), findsOneWidget);
    expect(
      tester.widget<OfflineBadge>(find.byType(OfflineBadge)).fetchedAt,
      gravado,
    );
  });

  testWidgets('enquanto carrega mostra o LoadingView', (tester) async {
    final espera = Completer<Loaded<Frequencia>>();
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) => espera.future;
    await _abrir(tester, repo, assentar: false);

    expect(find.byType(LoadingView), findsOneWidget);
    espera.complete(carregado(_frequencia()));
    await tester.pumpAndSettle();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('Matemática Exemplo'), findsOneWidget);
  });

  testWidgets('naoEncontrado mostra o ErrorView, sem tentar de novo', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async => throw const AppException(
        code: AppErrorCode.naoEncontrado,
        message: 'Recurso não encontrado.',
        statusCode: 404,
      );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(repo.frequenciaChamadas, hasLength(1));
  });

  testWidgets('erro transitório oferece tentar de novo e refaz a busca', (
    tester,
  ) async {
    var falhar = true;
    final repo = FakeAlunoRepository()
      ..aoBuscarFrequencia = (_) async {
        if (falhar) {
          throw const AppException(code: AppErrorCode.offline, message: '');
        }
        return carregado(_frequencia());
      };
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorView), findsNothing);
    expect(find.text('Matemática Exemplo'), findsOneWidget);
  });

  testWidgets('sem matrícula mostra o aviso e não pede a frequência', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(turmas: const []);
    await _abrir(tester, repo);

    expect(find.text('Você ainda não possui matrícula.'), findsOneWidget);
    expect(find.byType(ErrorView), findsNothing);
    expect(repo.frequenciaChamadas, isEmpty);
  });

  testWidgets('trocar a matrícula refaz a busca com o alunoTurmaId', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(
      turmas: [
        turmaDeTeste(1201),
        turmaDeTeste(1100, nome: 'Turma B'),
      ],
    );
    await _abrir(tester, repo);
    expect(repo.frequenciaChamadas, [null]);

    await tester.tap(find.byTooltip('Trocar matrícula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('matricula-1100')));
    await tester.pumpAndSettle();

    expect(repo.frequenciaChamadas, [null, 1100]);
  });

  testWidgets(
    'várias linhas com alunoDisciplinaId 0 e nomes iguais sobrevivem a uma '
    'atualização',
    (tester) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Frequencia comGrade(String sufixo) => _frequencia((j) {
        j['disciplinas'] = [
          for (var i = 0; i < 3; i++)
            {
              'alunoDisciplinaId': 0,
              'nomeDisciplina': 'Grade Exemplo$sufixo',
              'totalAulas': null,
              'totalFaltas': null,
              'percentualFrequencia': null,
              'dispensado': false,
            },
          {
            'alunoDisciplinaId': 5001,
            'nomeDisciplina': 'Real$sufixo',
            'totalAulas': 10,
            'totalFaltas': 1,
            'percentualFrequencia': 90,
            'dispensado': false,
          },
          {
            'alunoDisciplinaId': 5001,
            'nomeDisciplina': 'Real repetida$sufixo',
            'totalAulas': 10,
            'totalFaltas': 1,
            'percentualFrequencia': 90,
            'dispensado': false,
          },
        ];
      });
      var versao = '';
      final repo = FakeAlunoRepository()
        ..aoBuscarFrequencia = (_) async => carregado(comGrade(versao));
      final container = await _abrir(tester, repo);
      expect(find.text('Grade Exemplo'), findsNWidgets(3));

      versao = ' (nova)';
      container.invalidate(frequenciaProvider);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Grade Exemplo (nova)'), findsNWidgets(3));
      expect(find.text('Real (nova)'), findsOneWidget);
      expect(find.text('Real repetida (nova)'), findsOneWidget);
    },
  );

  testWidgets('puxar para atualizar refaz a busca', (tester) async {
    final repo = FakeAlunoRepository();
    await _abrir(tester, repo);
    expect(repo.frequenciaChamadas, hasLength(1));

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(repo.frequenciaChamadas, hasLength(2));
    expect(find.text('Matemática Exemplo'), findsOneWidget);
  });

  testWidgets('a escolha de matrícula é a mesma do boletim', (tester) async {
    final repo = FakeAlunoRepository();
    final container = await _abrir(tester, repo);
    container.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
    await tester.pumpAndSettle();
    expect(repo.frequenciaChamadas.last, 1100);
  });
}
