import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_boletim.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_page.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/aluno/matricula_selector.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';

import '../../support/fake_aluno_repository.dart';
import '../../support/fake_auth_controller.dart';

Boletim _boletim([void Function(Map<String, dynamic>)? ajustar]) {
  final json = fixtureJson('boletim.json');
  ajustar?.call(json);
  return Boletim.fromJson(json);
}

/// Página dentro de um `Scaffold` com o seletor no `AppBar` (como a casca) e
/// um roteador mínimo com a rota de conteúdos.
Future<ProviderContainer> _abrir(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  FakeAuthController? auth,
  bool assentar = true,
}) async {
  // Tela de celular em pé (a lista é preguiçosa: o que passa da tela não
  // é montado, e os cartões do boletim são mais altos que a tela padrão).
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          appBar: AppBar(actions: const [MatriculaSelector()]),
          body: const BoletimPage(),
        ),
      ),
      GoRoute(
        path: '/aluno/disciplinas/:id/conteudos',
        builder: (_, state) => Scaffold(
          body: Column(
            children: [
              Text('conteudos ${state.pathParameters['id']}'),
              Text('nome ${state.uri.queryParameters['nome']}'),
            ],
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [
      alunoRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(
        () => auth ?? FakeAuthController(Autenticado(sessaoDeTeste())),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  if (assentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return container;
}

/// Todos os textos exibidos dentro de [dentro].
Iterable<String> _textos(WidgetTester tester, Finder dentro) => tester
    .widgetList<Text>(find.descendant(of: dentro, matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');

Finder _linha(int alunoDisciplinaId) =>
    find.byKey(ValueKey('disciplina-$alunoDisciplinaId'));

/// Linha da grade sem registro (id 0), pela posição na lista de disciplinas.
Finder _linhaDaGrade(int indice) => find.byKey(ValueKey('grade-$indice'));

/// `0` isolado (não `40`, `10,0` etc.), com ou sem casas decimais.
final _zeroIsolado = RegExp(r'(^|[^\d,.])0([.,]0+)?($|[^\d,.])');

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('mostra Nota total (soma) e nunca a palavra Média', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('Nota total'), findsOneWidget);
    expect(find.text('143,5'), findsOneWidget);
    expect(find.textContaining('Média'), findsNothing);
    expect(find.textContaining('média'), findsNothing);
  });

  testWidgets('mostra turma, frequência geral e política como vieram', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('Turma Exemplo A'), findsOneWidget);
    expect(find.text('90,3%'), findsOneWidget);
    expect(find.textContaining('60,0'), findsOneWidget);
    expect(find.textContaining('75,0%'), findsOneWidget);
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

  testWidgets('situacaoFinal e situacao são exibidas exatamente como vieram', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('Parcial'), findsOneWidget);
    expect(find.textContaining('Concluido'), findsNWidgets(2));
    expect(find.textContaining('Dispensado'), findsOneWidget);
    // Sem acento, como o servidor manda (não "corrige").
    expect(find.textContaining('Ainda nao cursada'), findsOneWidget);
    expect(find.textContaining('Aprovado'), findsNothing);
    expect(find.textContaining('Reprovado'), findsNothing);
  });

  testWidgets('notas finais formatadas em pt-BR', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(
      find.descendant(of: _linha(5001), matching: find.text('78,5')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _linha(5002), matching: find.text('65,0')),
      findsOneWidget,
    );
  });

  testWidgets('disciplina dispensada mostra — e nenhum 0', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    final linha = _linha(5003);
    expect(linha, findsOneWidget);
    expect(
      find.descendant(of: linha, matching: find.text('—')),
      findsOneWidget,
    );
    for (final texto in _textos(tester, linha)) {
      expect(_zeroIsolado.hasMatch(texto), isFalse, reason: texto);
    }
  });

  testWidgets('disciplina sem registro (id 0) mostra — e nenhum 0', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    final linha = _linhaDaGrade(3);
    expect(
      find.descendant(of: linha, matching: find.text('—')),
      findsOneWidget,
    );
    for (final texto in _textos(tester, linha)) {
      expect(_zeroIsolado.hasMatch(texto), isFalse, reason: texto);
    }
  });

  testWidgets(
    'várias linhas com alunoDisciplinaId 0 sobrevivem a uma atualização',
    (tester) async {
      // Tela alta: todas as linhas ficam visíveis (a lista é preguiçosa).
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Normal no servidor: toda disciplina de módulo não iniciado vem com id 0.
      Boletim comGrade(String sufixo) => _boletim((j) {
        final disciplinas = (j['disciplinas'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .where((d) => d['alunoDisciplinaId'] != 0)
            .toList();
        for (var i = 1; i <= 3; i++) {
          disciplinas.add({
            'alunoDisciplinaId': 0,
            'nomeDisciplina': 'Grade Exemplo $i$sufixo',
            'nomeModulo': 'Módulo II',
            'cargaHoraria': 40,
            'dispensado': false,
            'situacao': 'Ainda nao cursada',
            'notaFinal': null,
            'notaRecuperacao': null,
            'notaFinalComRecuperacao': null,
            'etapas': null,
          });
        }
        j['disciplinas'] = disciplinas;
      });

      var versao = '';
      final repo = FakeAlunoRepository(
        aoBuscarBoletim: (_) async => carregado(comGrade(versao)),
      );
      final container = await _abrir(tester, repo);
      for (var i = 1; i <= 3; i++) {
        expect(find.text('Grade Exemplo $i'), findsOneWidget);
      }

      // Atualização (pull-to-refresh invalida os providers): a árvore é
      // mantida e reconstruída com os dados novos.
      versao = ' (atualizada)';
      container.invalidate(boletimProvider);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (var i = 1; i <= 3; i++) {
        expect(find.text('Grade Exemplo $i (atualizada)'), findsOneWidget);
      }
      // As linhas reais seguem ali.
      expect(_linha(5001), findsOneWidget);
      expect(_linha(5003), findsOneWidget);
    },
  );

  testWidgets('linha com alunoDisciplinaId 0 não é tocável', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    final tile = find.descendant(
      of: _linhaDaGrade(3),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(tile).onTap, isNull);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.textContaining('conteudos'), findsNothing);
  });

  testWidgets('"Ainda nao cursada" com id real não é tocável', (tester) async {
    // Tela alta: todas as linhas ficam visíveis (a lista é preguiçosa).
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _abrir(
      tester,
      FakeAlunoRepository(
        aoBuscarBoletim: (_) async => carregado(
          _boletim((j) {
            (j['disciplinas'] as List<dynamic>).add({
              'alunoDisciplinaId': 6001,
              'nomeDisciplina': 'Planejada Exemplo',
              'nomeModulo': 'Módulo III',
              'cargaHoraria': 40,
              'dispensado': false,
              'situacao': 'Ainda nao cursada',
              'notaFinal': null,
              'notaRecuperacao': null,
              'notaFinalComRecuperacao': null,
              'etapas': null,
            });
          }),
        ),
      ),
    );

    final tile = find.descendant(
      of: _linha(6001),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(tile).onTap, isNull);
  });

  testWidgets('disciplina dispensada também não abre conteúdos', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    final tile = find.descendant(
      of: _linha(5003),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(tile).onTap, isNull);
  });

  testWidgets('tocar na disciplina 5001 abre os conteúdos dela', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    await tester.tap(
      find.descendant(of: _linha(5001), matching: find.byType(ListTile)),
    );
    await tester.pumpAndSettle();

    expect(find.text('conteudos 5001'), findsOneWidget);
    // O nome vai na query, para o título da tela de conteúdos.
    expect(find.text('nome Matemática Exemplo'), findsOneWidget);
  });

  testWidgets('etapas aparecem ao expandir e não antes', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('1ª Etapa'), findsNothing);

    await tester.tap(
      find.descendant(
        of: _linha(5001),
        matching: find.byKey(const ValueKey('expandir-etapas')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1ª Etapa'), findsOneWidget);
    expect(find.text('38,0'), findsOneWidget);
    expect(find.text('2ª Etapa'), findsOneWidget);
    expect(find.text('40,5'), findsOneWidget);
    // Expandir não navega.
    expect(find.textContaining('conteudos'), findsNothing);
  });

  testWidgets('disciplina sem etapas não oferece expandir', (tester) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(
      find.descendant(
        of: _linha(5003),
        matching: find.byKey(const ValueKey('expandir-etapas')),
      ),
      findsNothing,
    );
  });

  testWidgets('frequenciaGeral e notaTotal nulas mostram —', (tester) async {
    final repo = FakeAlunoRepository(
      aoBuscarBoletim: (_) async => carregado(
        _boletim((j) {
          j['frequenciaGeral'] = null;
          j['notaTotal'] = null;
        }),
      ),
    );
    await _abrir(tester, repo);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('frequencia-geral')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('nota-total')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('dado novo não mostra o aviso de dado antigo', (tester) async {
    await _abrir(tester, FakeAlunoRepository());
    expect(find.byType(OfflineBadge), findsNothing);
  });

  testWidgets('dado antigo mostra o OfflineBadge com o fetchedAt original', (
    tester,
  ) async {
    final gravado = DateTime.utc(2026, 12, 10, 8, 5);
    final repo = FakeAlunoRepository(
      aoBuscarBoletim: (_) async =>
          carregado(_boletim(), antigo: true, em: gravado),
    );
    await _abrir(tester, repo);

    final badge = tester.widget<OfflineBadge>(find.byType(OfflineBadge));
    expect(badge.fetchedAt, gravado);
    expect(find.byType(OfflineBadge), findsOneWidget);
  });

  testWidgets('naoEncontrado mostra o ErrorView, sem tentar de novo', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(
      aoBuscarBoletim: (_) async => throw const AppException(
        code: AppErrorCode.naoEncontrado,
        message: 'Recurso não encontrado.',
        statusCode: 404,
      ),
    );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Este item não existe mais.'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(find.text('Nota total'), findsNothing);
    expect(repo.boletimChamadas, hasLength(1));
  });

  testWidgets('erro transitório oferece tentar de novo e refaz a busca', (
    tester,
  ) async {
    var falhar = true;
    final repo = FakeAlunoRepository(
      aoBuscarBoletim: (_) async {
        if (falhar) {
          throw const AppException(
            code: AppErrorCode.offline,
            message: 'Sem conexão.',
          );
        }
        return carregado(_boletim());
      },
    );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorView), findsNothing);
    expect(find.text('Nota total'), findsOneWidget);
  });

  testWidgets('erro silencioso (sessão inválida) não desenha nada', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(
      aoBuscarBoletim: (_) async => throw const AppException(
        code: AppErrorCode.sessaoInvalida,
        message: 'Sessão expirada.',
      ),
    );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget); // o widget existe...
    expect(find.byType(Icon), findsNothing); // ...mas não desenha ícone
    expect(find.textContaining('sessão'), findsNothing);
    expect(find.text('Tentar novamente'), findsNothing);
  });

  testWidgets('enquanto carrega mostra o LoadingView', (tester) async {
    final espera = Completer<Loaded<Boletim>>();
    final repo = FakeAlunoRepository(aoBuscarBoletim: (_) => espera.future);
    await _abrir(tester, repo, assentar: false);

    expect(find.byType(LoadingView), findsOneWidget);
    espera.complete(carregado(_boletim()));
    await tester.pumpAndSettle();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('Nota total'), findsOneWidget);
  });

  testWidgets('sem matrícula mostra o aviso em vez de erro', (tester) async {
    final repo = FakeAlunoRepository(turmas: const []);
    await _abrir(tester, repo);

    expect(find.text('Você ainda não possui matrícula.'), findsOneWidget);
    expect(find.byType(ErrorView), findsNothing);
    // Sem matrícula o boletim nem é pedido (o servidor responderia 404).
    expect(repo.boletimChamadas, isEmpty);
  });

  testWidgets('falha ao listar as matrículas mostra o ErrorView', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarTurmas = () async => throw const AppException(
        code: AppErrorCode.offline,
        message: 'Sem conexão.',
      );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(repo.boletimChamadas, isEmpty);
  });

  group('MatriculaSelector', () {
    FakeAlunoRepository duasMatriculas() => FakeAlunoRepository(
      turmas: [
        turmaDeTeste(1201, periodo: '2026/2'),
        turmaDeTeste(
          1100,
          nome: 'Turma Exemplo B',
          periodo: '2025/1',
          ativa: false,
        ),
      ],
    );

    testWidgets('não aparece com uma só matrícula', (tester) async {
      await _abrir(tester, FakeAlunoRepository());
      expect(find.byTooltip('Trocar matrícula'), findsNothing);
    });

    testWidgets('aparece com mais de uma matrícula e lista todas', (
      tester,
    ) async {
      await _abrir(tester, duasMatriculas());

      await tester.tap(find.byTooltip('Trocar matrícula'));
      await tester.pumpAndSettle();

      expect(find.text('Turma Exemplo A'), findsWidgets);
      expect(find.text('Turma Exemplo B'), findsOneWidget);
      expect(find.textContaining('2026/2'), findsOneWidget);
      expect(find.textContaining('2025/1'), findsOneWidget);
      // A matrícula usada vem marcada; só uma é a ativa.
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.text('Ativa'), findsOneWidget);
    });

    testWidgets('trocar a matrícula refaz a busca com o alunoTurmaId', (
      tester,
    ) async {
      final repo = duasMatriculas();
      repo.aoBuscarBoletim = (id) async => carregado(
        _boletim((j) {
          j['alunoTurmaId'] = id ?? 1201;
          j['nomeTurma'] = id == 1100 ? 'Turma Exemplo B' : 'Turma Exemplo A';
        }),
      );
      final container = await _abrir(tester, repo);
      expect(repo.boletimChamadas, [null]);

      await tester.tap(find.byTooltip('Trocar matrícula'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('matricula-1100')));
      await tester.pumpAndSettle();

      expect(repo.boletimChamadas, [null, 1100]);
      expect(container.read(alunoTurmaSelecionadaProvider), 1100);
      // A folha fecha e o boletim novo aparece.
      expect(find.byKey(const ValueKey('matricula-1100')), findsNothing);
      expect(find.text('Turma Exemplo B'), findsOneWidget);
    });

    testWidgets('a matrícula escolhida fica marcada ao reabrir', (
      tester,
    ) async {
      final repo = duasMatriculas();
      repo.aoBuscarBoletim = (id) async =>
          carregado(_boletim((j) => j['alunoTurmaId'] = id ?? 1201));
      await _abrir(tester, repo);

      await tester.tap(find.byTooltip('Trocar matrícula'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('matricula-1100')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Trocar matrícula'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('matricula-1100')),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('matricula-1201')),
          matching: find.byIcon(Icons.check),
        ),
        findsNothing,
      );
    });
  });

  group('alunoTurmaSelecionadaProvider', () {
    ProviderContainer container(FakeAuthController auth) {
      final c = ProviderContainer(
        overrides: [authControllerProvider.overrideWith(() => auth)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('começa nulo (padrão do servidor)', () {
      final c = container(FakeAuthController(Autenticado(sessaoDeTeste())));
      expect(c.read(alunoTurmaSelecionadaProvider), isNull);
    });

    test('volta a nulo no logout e no login de outro usuário', () {
      final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
      final c = container(auth);
      c.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
      expect(c.read(alunoTurmaSelecionadaProvider), 1100);

      auth.definir(const NaoAutenticado());
      expect(c.read(alunoTurmaSelecionadaProvider), isNull);

      // Usuário B entra: não herda a escolha do A.
      c.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
      auth.definir(Autenticado(sessaoDeTeste()));
      expect(c.read(alunoTurmaSelecionadaProvider), isNull);
    });

    test('volta a nulo na troca de contexto', () {
      final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
      final c = container(auth);
      c.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;

      auth.definir(Autenticado(sessaoDeTeste(perfil: PerfilApp.professor)));
      expect(c.read(alunoTurmaSelecionadaProvider), isNull);
    });

    test('mesma sessão (refresh de token, me carregado) mantém a escolha', () {
      final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
      final c = container(auth);
      c.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;

      auth.definir(Autenticado(sessaoDeTeste()));
      expect(c.read(alunoTurmaSelecionadaProvider), 1100);
    });
  });
}
