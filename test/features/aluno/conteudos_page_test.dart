import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_conteudo.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/aluno/conteudos/conteudos_page.dart';
import 'package:segepes_app/features/aluno/conteudos/conteudos_providers.dart';

import '../../support/abrir_tela_aluno.dart';
import '../../support/fake_aluno_repository.dart';

ConteudoAula _c(
  String data,
  String? conteudo, [
  String presenca = 'Presente',
]) => ConteudoAula.fromJson({
  'data': data,
  'conteudo': conteudo,
  'presenca': presenca,
});

FakeAlunoRepository _com(List<ConteudoAula> itens) =>
    FakeAlunoRepository()..aoBuscarConteudos = (_, _) async => carregado(itens);

/// Roteador mínimo com a mesma rota do app: a tela vem de
/// `ConteudosPage.daRota`. Começa em [inicial] (uma rota profunda simula o
/// link direto, sem tela anterior).
Future<ProviderContainer> _abrir(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  String inicial =
      '/aluno/disciplinas/5001/conteudos?nome=Matem%C3%A1tica%20Exemplo',
  bool assentar = true,
}) {
  final router = GoRouter(
    initialLocation: inicial,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('inicio')),
      ),
      GoRoute(
        path: '/aluno/boletim',
        builder: (_, _) => const Scaffold(body: Text('boletim')),
      ),
      GoRoute(
        path: '/aluno/disciplinas/:id/conteudos',
        builder: (_, state) => ConteudosPage.daRota(state),
      ),
    ],
  );
  addTearDown(router.dispose);
  return abrirTelaAluno(
    tester,
    repo,
    MaterialApp.router(routerConfig: router),
    assentar: assentar,
  );
}

double _y(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('mais recente primeiro, com a data em pt-BR', (tester) async {
    final repo = _com([
      _c('2026-11-19', 'Mais antiga'),
      _c('2026-12-10', 'Mais nova'),
      _c('2026-11-26', 'Do meio'),
    ]);
    await _abrir(tester, repo);

    expect(find.text('10/12/2026'), findsOneWidget);
    final nova = _y(tester, find.text('Mais nova'));
    final meio = _y(tester, find.text('Do meio'));
    final antiga = _y(tester, find.text('Mais antiga'));
    expect(nova, lessThan(meio));
    expect(meio, lessThan(antiga));
  });

  testWidgets('mesma data mantém a ordem do servidor', (tester) async {
    final repo = _com([
      _c('2026-12-10', 'Primeira do servidor'),
      _c('2026-12-10', 'Segunda do servidor'),
      _c('2026-12-11', 'Mais nova'),
    ]);
    await _abrir(tester, repo);

    expect(
      _y(tester, find.text('Mais nova')),
      lessThan(_y(tester, find.text('Primeira do servidor'))),
    );
    expect(
      _y(tester, find.text('Primeira do servidor')),
      lessThan(_y(tester, find.text('Segunda do servidor'))),
    );
  });

  testWidgets('conteudo nulo mostra o texto padrão', (tester) async {
    await _abrir(tester, _com([_c('2026-12-10', null)]));

    expect(find.text('Conteúdo não informado pelo professor.'), findsOneWidget);
  });

  testWidgets('conteudo informado é exibido como veio', (tester) async {
    await _abrir(tester, _com([_c('2026-12-10', 'Equações do segundo grau.')]));

    expect(find.text('Equações do segundo grau.'), findsOneWidget);
    expect(find.text('Conteúdo não informado pelo professor.'), findsNothing);
  });

  testWidgets('Falta e FaltaJustificada têm rótulos distintos', (tester) async {
    await _abrir(
      tester,
      _com([
        _c('2026-12-10', 'a', 'Presente'),
        _c('2026-12-09', 'b', 'Falta'),
        _c('2026-12-08', 'c', 'FaltaJustificada'),
        _c('2026-12-07', 'd', 'Indefinido'),
      ]),
    );

    expect(find.text('Presente'), findsOneWidget);
    expect(find.text('Falta'), findsOneWidget);
    expect(find.text('Falta justificada'), findsOneWidget);
    expect(find.text('Não registrada'), findsOneWidget);
    // O texto cru do servidor não vaza para a tela.
    expect(find.text('FaltaJustificada'), findsNothing);
    expect(find.text('Indefinido'), findsNothing);
  });

  testWidgets('presença desconhecida mostra o texto cru sem quebrar', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([_c('2026-12-10', 'a', 'Atrasado'), _c('2026-12-09', 'b', '')]),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Atrasado'), findsOneWidget);
    // Vazia: "—", nunca em branco.
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('lista vazia mostra o aviso', (tester) async {
    await _abrir(tester, _com(const []));

    expect(find.text('Nenhum conteúdo registrado.'), findsOneWidget);
    expect(find.byType(ErrorView), findsNothing);
  });

  group('alunoDisciplinaId <= 0', () {
    for (final id in [0, -3]) {
      testWidgets('$id: não chama a API e mostra "Sem conteúdo disponível"', (
        tester,
      ) async {
        final repo = _com([_c('2026-12-10', 'não deve aparecer')]);
        await _abrir(tester, repo, inicial: '/aluno/disciplinas/$id/conteudos');

        expect(find.text('Sem conteúdo disponível'), findsOneWidget);
        expect(repo.conteudosChamadas, isEmpty);
        expect(find.byType(ErrorView), findsNothing);
        expect(find.byType(LoadingView), findsNothing);
      });
    }

    testWidgets('id que não é número também não chama a API', (tester) async {
      final repo = _com(const []);
      await _abrir(tester, repo, inicial: '/aluno/disciplinas/abc/conteudos');

      expect(find.text('Sem conteúdo disponível'), findsOneWidget);
      expect(repo.conteudosChamadas, isEmpty);
    });
  });

  testWidgets('naoEncontrado mostra o ErrorView, sem tentar de novo', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarConteudos = (_, _) async => throw const AppException(
        code: AppErrorCode.naoEncontrado,
        message: 'Recurso não encontrado.',
        statusCode: 404,
      );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Este item não existe mais.'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(repo.conteudosChamadas, hasLength(1));
  });

  testWidgets('erro transitório oferece tentar de novo e refaz a busca', (
    tester,
  ) async {
    var falhar = true;
    final repo = FakeAlunoRepository()
      ..aoBuscarConteudos = (_, _) async {
        if (falhar) {
          throw const AppException(code: AppErrorCode.offline, message: '');
        }
        return carregado([_c('2026-12-10', 'Voltou')]);
      };
    await _abrir(tester, repo);

    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.text('Voltou'), findsOneWidget);
  });

  testWidgets('enquanto carrega mostra o LoadingView', (tester) async {
    final espera = Completer<Loaded<List<ConteudoAula>>>();
    final repo = FakeAlunoRepository()
      ..aoBuscarConteudos = (_, _) => espera.future;
    await _abrir(tester, repo, assentar: false);

    expect(find.byType(LoadingView), findsOneWidget);
    espera.complete(carregado([_c('2026-12-10', 'Chegou')]));
    await tester.pumpAndSettle();
    expect(find.text('Chegou'), findsOneWidget);
  });

  testWidgets('dado antigo mostra o OfflineBadge com o fetchedAt original', (
    tester,
  ) async {
    final gravado = DateTime.utc(2026, 12, 10, 8, 5);
    final repo = FakeAlunoRepository()
      ..aoBuscarConteudos = (_, _) async =>
          carregado([_c('2026-12-10', 'x')], antigo: true, em: gravado);
    await _abrir(tester, repo);

    expect(
      tester.widget<OfflineBadge>(find.byType(OfflineBadge)).fetchedAt,
      gravado,
    );
  });

  testWidgets('dado novo não mostra o aviso de dado antigo', (tester) async {
    await _abrir(tester, FakeAlunoRepository());
    expect(find.byType(OfflineBadge), findsNothing);
  });

  group('matrícula escolhida', () {
    testWidgets('sem escolha não manda alunoTurmaId', (tester) async {
      final repo = FakeAlunoRepository();
      await _abrir(tester, repo);

      expect(repo.conteudosChamadas, [(5001, null)]);
    });

    testWidgets('com escolha manda o alunoTurmaId e refaz ao trocar', (
      tester,
    ) async {
      final repo = FakeAlunoRepository();
      final container = await _abrir(tester, repo);

      container.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
      await tester.pumpAndSettle();

      expect(repo.conteudosChamadas, [(5001, null), (5001, 1100)]);
    });
  });

  group('AppBar', () {
    testWidgets('título é o nome da disciplina quando conhecido', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Matemática Exemplo'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('sem nome (link direto) o título é "Conteúdos"', (
      tester,
    ) async {
      await _abrir(
        tester,
        FakeAlunoRepository(),
        inicial: '/aluno/disciplinas/5001/conteudos',
      );

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Conteúdos'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('nome vazio ou só espaços também cai em "Conteúdos"', (
      tester,
    ) async {
      await _abrir(
        tester,
        FakeAlunoRepository(),
        inicial: '/aluno/disciplinas/5001/conteudos?nome=%20%20',
      );

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Conteúdos'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tem botão de voltar que fecha a tela', (tester) async {
      final repo = FakeAlunoRepository();
      await _abrir(tester, repo, inicial: '/');
      final router = GoRouter.of(tester.element(find.text('inicio')));
      unawaited(router.push('/aluno/disciplinas/5001/conteudos?nome=X'));
      await tester.pumpAndSettle();

      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('inicio'), findsOneWidget);
    });

    testWidgets('em link direto o voltar leva ao boletim', (tester) async {
      await _abrir(
        tester,
        FakeAlunoRepository(),
        inicial: '/aluno/disciplinas/5001/conteudos',
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('boletim'), findsOneWidget);
    });

    testWidgets('a tela de "Sem conteúdo disponível" também tem AppBar e '
        'voltar', (tester) async {
      await _abrir(
        tester,
        FakeAlunoRepository(),
        inicial: '/aluno/disciplinas/0/conteudos?nome=Informática',
      );

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Informática'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    });
  });

  testWidgets('linhas idênticas (mesma data e conteúdo) sobrevivem a uma '
      'atualização', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var sufixo = '';
    final repo = FakeAlunoRepository()
      ..aoBuscarConteudos = (_, _) async => carregado([
        _c('2026-12-10', 'Igual$sufixo'),
        _c('2026-12-10', 'Igual$sufixo'),
        _c('2026-12-10', null),
        _c('2026-12-10', null),
      ]);
    final container = await _abrir(tester, repo);
    expect(find.text('Igual'), findsNWidgets(2));

    sufixo = ' (nova)';
    container.invalidate(conteudosProvider(5001));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Igual (nova)'), findsNWidgets(2));
    expect(
      find.text('Conteúdo não informado pelo professor.'),
      findsNWidgets(2),
    );
  });

  testWidgets('puxar para atualizar refaz a busca', (tester) async {
    final repo = FakeAlunoRepository();
    await _abrir(tester, repo);
    expect(repo.conteudosChamadas, hasLength(1));

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(repo.conteudosChamadas, hasLength(2));
  });
}
