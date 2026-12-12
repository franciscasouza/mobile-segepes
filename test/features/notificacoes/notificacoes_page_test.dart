import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/data/models/notificacao.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/notificacoes/notificacoes_providers.dart';

import '../../support/fake_auth_controller.dart';
import '../../support/notificacoes_harness.dart';

const _marcarTodas = 'Marcar todas como lidas';
const _carregarMais = 'Carregar mais';

Finder _linha(int id) => find.byKey(ValueKey('notificacao-$id'));
Finder _naoLida(int id) => find.byKey(ValueKey('nao-lida-$id'));

/// Títulos na ordem em que aparecem (de cima para baixo).
List<String> _titulos(WidgetTester tester) {
  final textos = [
    for (final t in tester.widgetList<Text>(find.textContaining('Titulo ')))
      (t.data ?? '', tester.getTopLeft(find.byWidget(t)).dy),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final t in textos) t.$1];
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('lista', () {
    testWidgets('do id maior para o menor, como o servidor devolveu', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([notif(30), notif(20), notif(10)]);
      await abrirNotificacoes(tester, repo);

      expect(_titulos(tester), ['Titulo 30', 'Titulo 20', 'Titulo 10']);
      expect(repo.listarChamadas, [null]);
      expect(find.text('Notificações'), findsOneWidget);
    });

    testWidgets('tipo desconhecido e campos vazios aparecem como vieram', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([
          notif(
            5,
            titulo: 'Titulo 5 novo',
            mensagem: 'Texto do servidor',
            tipo: 'TipoNovoDoServidor',
            entidadeId: 9,
            entidadeTipo: 'EntidadeNova',
          ),
          notif(4, mensagem: '', tipo: ''),
        ]);
      await abrirNotificacoes(tester, repo);

      expect(find.text('Titulo 5 novo'), findsOneWidget);
      expect(find.text('Texto do servidor'), findsOneWidget);
      expect(find.text('Titulo 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lista vazia mostra aviso e não oferece ações', (tester) async {
      final repo = FakeNotificacoesRepository();
      await abrirNotificacoes(tester, repo);

      expect(find.text('Você não tem notificações.'), findsOneWidget);
      expect(find.text(_marcarTodas), findsNothing);
      expect(find.text(_carregarMais), findsNothing);
    });

    testWidgets('data é horário de parede: não desloca com o fuso', (
      tester,
    ) async {
      // Roda também sob TZ=Asia/Tokyo (ver relatório): a hora não pode mudar.
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([
          notif(2, data: '2026-12-11T21:30:00'),
          notif(1, data: '2026-12-10T00:05:00'),
        ]);
      await abrirNotificacoes(tester, repo);

      expect(find.textContaining('11/12/2026 21:30'), findsOneWidget);
      expect(find.textContaining('10/12/2026 00:05'), findsOneWidget);
    });

    testWidgets('botão voltar na barra', (tester) async {
      final repo = FakeNotificacoesRepository();
      await abrirNotificacoes(tester, repo);
      expect(find.byTooltip('Voltar'), findsOneWidget);
    });
  });

  group('carregar mais', () {
    testWidgets(
      'usa antesDeId = proximoAntesDeId e some quando o cursor é nulo',
      (tester) async {
        final repo = FakeNotificacoesRepository()
          ..aoListar = (antes) async => antes == null
              ? pagina([notif(30), notif(20)], proximo: 20)
              : pagina([notif(10), notif(5)]);
        await abrirNotificacoes(tester, repo);

        expect(find.text(_carregarMais), findsOneWidget);
        await tester.tap(find.text(_carregarMais));
        await tester.pumpAndSettle();

        expect(repo.listarChamadas, [null, 20]);
        expect(_titulos(tester), [
          'Titulo 30',
          'Titulo 20',
          'Titulo 10',
          'Titulo 5',
        ]);
        expect(find.text(_carregarMais), findsNothing);
      },
    );

    testWidgets('sem cursor na primeira página não há "carregar mais"', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([notif(2), notif(1)]);
      await abrirNotificacoes(tester, repo);
      expect(find.text(_carregarMais), findsNothing);
    });

    testWidgets('toque duplo faz uma só busca', (tester) async {
      final espera = Completer<NotificacoesPagina>();
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async {
          if (antes == null) return pagina([notif(3), notif(2)], proximo: 2);
          return await espera.future;
        };
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_carregarMais));
      await tester.pump();
      // Em andamento: o botão fica desabilitado/substituído; um segundo toque
      // não pode disparar outra busca.
      final botao = find.text(_carregarMais);
      if (botao.evaluate().isNotEmpty) {
        await tester.tap(botao, warnIfMissed: false);
        await tester.pump();
      }
      expect(repo.listarChamadas, [null, 2]);

      espera.complete(pagina([notif(1)]));
      await tester.pumpAndSettle();
      expect(_titulos(tester), ['Titulo 3', 'Titulo 2', 'Titulo 1']);
      expect(repo.listarChamadas, [null, 2]);
    });

    testWidgets('mesmo id em duas páginas aparece uma vez', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async => antes == null
            ? pagina([notif(30), notif(20)], proximo: 20)
            // O servidor repete o 20 (chegou notificação nova entre as
            // buscas e o cursor andou).
            : pagina([notif(20), notif(10)], proximo: 10);
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();

      expect(_titulos(tester), ['Titulo 30', 'Titulo 20', 'Titulo 10']);
      expect(_linha(20), findsOneWidget);
      expect(tester.takeException(), isNull);
      // E ainda há mais.
      expect(find.text(_carregarMais), findsOneWidget);
    });

    testWidgets('falha ao carregar mais mantém a lista e avisa uma vez', (
      tester,
    ) async {
      var falhar = true;
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async {
          if (antes == null) return pagina([notif(2), notif(1)], proximo: 1);
          if (falhar) throw erroApp(AppErrorCode.offline);
          return pagina([notif(0)]);
        };
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();

      expect(_titulos(tester), ['Titulo 2', 'Titulo 1']);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('Sem conexão'), findsOneWidget);
      // O botão continua: dá para tentar de novo.
      falhar = false;
      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();
      expect(_titulos(tester), ['Titulo 2', 'Titulo 1', 'Titulo 0']);
    });

    testWidgets('página que chega depois de um refresh é descartada', (
      tester,
    ) async {
      final espera = Completer<NotificacoesPagina>();
      var primeira = 0;
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async {
          if (antes == null) {
            primeira++;
            return primeira == 1
                ? pagina([notif(30), notif(20)], proximo: 20)
                : pagina([notif(50), notif(40)], proximo: 40);
          }
          return await espera.future;
        };
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_carregarMais));
      await tester.pump();
      // Refresh enquanto a segunda página ainda não chegou.
      app.container.invalidate(notificacoesProvider);
      await tester.pumpAndSettle();
      expect(_titulos(tester), ['Titulo 50', 'Titulo 40']);

      espera.complete(pagina([notif(10), notif(5)]));
      await tester.pumpAndSettle();

      // Nada da página velha entra na lista nova.
      expect(_titulos(tester), ['Titulo 50', 'Titulo 40']);
      // E o cursor continua o da lista nova.
      repo.aoListar = (antes) async => pagina([notif(30)]);
      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();
      expect(repo.listarChamadas.last, 40);
    });
  });

  group('puxar para atualizar', () {
    testWidgets('refaz a primeira página, troca a lista e refaz a contagem', (
      tester,
    ) async {
      var chamadas = 0;
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async {
          if (antes != null) return pagina([notif(10)]);
          chamadas++;
          return chamadas == 1
              ? pagina([notif(30), notif(20)], proximo: 20)
              : pagina([notif(40), notif(30)]);
        };
      final app = await abrirNotificacoes(tester, repo);
      // Mantém a contagem viva, como a casca faz.
      app.container.listen(notificacoesNaoLidasProvider, (_, _) {});
      await tester.pump();
      final contagensAntes = repo.contagemChamadas;

      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();
      expect(_titulos(tester), ['Titulo 30', 'Titulo 20', 'Titulo 10']);

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(repo.listarChamadas, [null, 20, null]);
      expect(_titulos(tester), ['Titulo 40', 'Titulo 30']);
      expect(find.text(_carregarMais), findsNothing);
      expect(repo.contagemChamadas, greaterThan(contagensAntes));
    });

    testWidgets('com repetição de ids entre páginas e depois um refresh', (
      tester,
    ) async {
      var chamadas = 0;
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async {
          if (antes == null) {
            chamadas++;
            return pagina([notif(30), notif(20)], proximo: 20);
          }
          return pagina([notif(20), notif(10)]);
        };
      await abrirNotificacoes(tester, repo);
      await tester.tap(find.text(_carregarMais));
      await tester.pumpAndSettle();
      expect(_titulos(tester), ['Titulo 30', 'Titulo 20', 'Titulo 10']);

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(chamadas, 2);
      expect(_titulos(tester), ['Titulo 30', 'Titulo 20']);
      expect(find.text(_carregarMais), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('erros de carregamento', () {
    testWidgets('offline: erro com "Tentar novamente" que refaz a busca', (
      tester,
    ) async {
      var falhar = true;
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async {
          if (falhar) throw erroApp(AppErrorCode.offline);
          return pagina([notif(1)]);
        };
      await abrirNotificacoes(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
      expect(find.text('Titulo 1'), findsNothing);

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('Titulo 1'), findsOneWidget);
      expect(repo.listarChamadas, [null, null]);
    });

    testWidgets('erro não transitório não oferece nova tentativa', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async =>
            throw erroApp(AppErrorCode.requisicaoInvalida);
      await abrirNotificacoes(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('erro silencioso (sessão inválida) não desenha nada', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => throw erroApp(AppErrorCode.sessaoInvalida);
      await abrirNotificacoes(tester, repo);

      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.textContaining('sessão'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('exceção que não é AppException vira erro genérico', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => throw StateError('segredo interno');
      await abrirNotificacoes(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.textContaining('segredo'), findsNothing);
    });
  });

  group('tocar numa notificação', () {
    testWidgets(
      'não lida de solicitação: marca como lida e abre a solicitação',
      (tester) async {
        final repo = FakeNotificacoesRepository()
          ..aoListar = (_) async => pagina([
            notif(9, entidadeId: 77, entidadeTipo: 'SolicitacaoAluno'),
          ]);
        final app = await abrirNotificacoes(tester, repo);
        expect(_naoLida(9), findsOneWidget);

        await tester.tap(find.text('Titulo 9'));
        await tester.pumpAndSettle();

        expect(repo.marcadasLidas, [9]);
        expect(rotaDoTopo(app.router), '/aluno/solicitacoes/77');
        expect(find.text('detalhe da solicitacao 77'), findsOneWidget);

        // Voltando, a linha já aparece como lida.
        app.router.pop();
        await tester.pumpAndSettle();
        expect(_naoLida(9), findsNothing);
        expect(find.text('Titulo 9'), findsOneWidget);
      },
    );

    testWidgets('avaliação leva ao boletim', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async =>
            pagina([notif(9, entidadeId: 5, entidadeTipo: 'Avaliacao')]);
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();

      expect(repo.marcadasLidas, [9]);
      expect(rotaDoTopo(app.router), '/aluno/boletim');
      expect(find.text('tela do boletim'), findsOneWidget);
    });

    testWidgets('outro tipo ou sem id só marca como lida', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([
          notif(9, entidadeId: 3, entidadeTipo: 'Nota'),
          notif(8),
          notif(7, entidadeTipo: 'SolicitacaoAluno'),
        ]);
      final app = await abrirNotificacoes(tester, repo);

      for (final id in [9, 8, 7]) {
        await tester.tap(find.text('Titulo $id'));
        await tester.pumpAndSettle();
        expect(rotaDoTopo(app.router), '/notificacoes', reason: '$id');
      }
      expect(repo.marcadasLidas, [9, 8, 7]);
      expect(_naoLida(9), findsNothing);
      expect(_naoLida(8), findsNothing);
      expect(_naoLida(7), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('já lida só navega, sem marcar de novo', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([
          notif(
            9,
            lida: true,
            entidadeId: 77,
            entidadeTipo: 'SolicitacaoAluno',
          ),
        ]);
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();

      expect(repo.marcadasLidas, isEmpty);
      expect(rotaDoTopo(app.router), '/aluno/solicitacoes/77');
    });

    testWidgets('naoEncontrado ao marcar é ignorado e a navegação acontece', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([
          notif(9, entidadeId: 77, entidadeTipo: 'SolicitacaoAluno'),
        ]))
        ..aoMarcarLida = (_) async => throw erroApp(AppErrorCode.naoEncontrado);
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();

      expect(repo.marcadasLidas, [9]);
      expect(rotaDoTopo(app.router), '/aluno/solicitacoes/77');
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('não existe mais'), findsNothing);
      app.router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Titulo 9'), findsOneWidget);
    });

    testWidgets('outra falha ao marcar não bloqueia: navega, avisa uma vez e '
        'a linha volta a não lida', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([
          notif(9, entidadeId: 77, entidadeTipo: 'SolicitacaoAluno'),
        ]))
        ..aoMarcarLida = (_) async => throw erroApp(AppErrorCode.offline);
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();

      expect(rotaDoTopo(app.router), '/aluno/solicitacoes/77');
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('Sem conexão'), findsOneWidget);

      app.router.pop();
      await tester.pumpAndSettle();
      expect(_naoLida(9), findsOneWidget);
    });

    testWidgets(
      'falha silenciosa (sessão inválida) ao marcar não mostra nada',
      (tester) async {
        final repo = FakeNotificacoesRepository()
          ..aoListar = ((_) async => pagina([notif(9)]))
          ..aoMarcarLida = (_) async =>
              throw erroApp(AppErrorCode.sessaoInvalida);
        await abrirNotificacoes(tester, repo);

        await tester.tap(find.text('Titulo 9'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets(
      'toque repetido em quem está sendo marcada não marca duas vezes',
      (tester) async {
        final espera = Completer<void>();
        final repo = FakeNotificacoesRepository()
          ..aoListar = ((_) async => pagina([notif(9)]))
          ..aoMarcarLida = (_) => espera.future;
        await abrirNotificacoes(tester, repo);

        await tester.tap(find.text('Titulo 9'));
        await tester.pump();
        await tester.tap(find.text('Titulo 9'));
        await tester.pump();
        await tester.tap(find.text('Titulo 9'));
        await tester.pump();
        expect(repo.marcadasLidas, [9]);

        espera.complete();
        await tester.pumpAndSettle();
        expect(repo.marcadasLidas, [9]);
      },
    );
  });

  group('marcar todas como lidas', () {
    testWidgets('chama o servidor, marca tudo como lido e esconde o botão', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async =>
            pagina([notif(3), notif(2, lida: true), notif(1)]);
      await abrirNotificacoes(tester, repo);
      expect(_naoLida(3), findsOneWidget);
      expect(_naoLida(1), findsOneWidget);

      await tester.tap(find.text(_marcarTodas));
      await tester.pumpAndSettle();

      expect(repo.marcarTodasChamadas, 1);
      expect(_naoLida(3), findsNothing);
      expect(_naoLida(1), findsNothing);
      expect(find.text(_marcarTodas), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('fica desabilitado enquanto envia', (tester) async {
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([notif(3)]))
        ..aoMarcarTodas = () => espera.future;
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_marcarTodas));
      await tester.pump();
      final botao = find.ancestor(
        of: find.text(_marcarTodas),
        matching: find.byType(TextButton),
      );
      expect(tester.widget<TextButton>(botao).onPressed, isNull);
      await tester.tap(find.text(_marcarTodas), warnIfMissed: false);
      await tester.pump();
      expect(repo.marcarTodasChamadas, 1);

      espera.complete();
      await tester.pumpAndSettle();
      expect(repo.marcarTodasChamadas, 1);
    });

    testWidgets('não aparece quando tudo já está lido', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => pagina([notif(2, lida: true)]);
      await abrirNotificacoes(tester, repo);
      expect(find.text(_marcarTodas), findsNothing);
    });

    testWidgets('falha mostra o erro uma vez e mantém as não lidas', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([notif(3), notif(1)]))
        ..aoMarcarTodas = () async => throw erroApp(AppErrorCode.erroInterno);
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_marcarTodas));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('Algo deu errado'), findsOneWidget);
      expect(_naoLida(3), findsOneWidget);
      expect(_naoLida(1), findsOneWidget);
      // O botão volta a ficar disponível.
      expect(find.text(_marcarTodas), findsOneWidget);
    });

    testWidgets('falha silenciosa não mostra nada', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([notif(3)]))
        ..aoMarcarTodas = () async =>
            throw erroApp(AppErrorCode.sessaoInvalida);
      await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_marcarTodas));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('selo do sino', () {
    testWidgets('acompanha o que o usuário lê', (tester) async {
      var naoLidas = 2;
      final repo = FakeNotificacoesRepository()
        ..aoContar = (() async => naoLidas)
        ..aoListar = ((_) async => pagina([notif(2), notif(1)]))
        ..aoMarcarLida = ((_) async {
          naoLidas--;
        })
        ..aoMarcarTodas = (() async {
          naoLidas = 0;
        });
      final app = await abrirNotificacoes(
        tester,
        repo,
        inicial: '/aluno/boletim',
      );
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      expect(rotaDoTopo(app.router), '/notificacoes');

      await tester.tap(find.text('Titulo 2'));
      await tester.pumpAndSettle();

      app.router.pop();
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);

      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_marcarTodas));
      await tester.pumpAndSettle();
      app.router.pop();
      await tester.pumpAndSettle();

      final selo = tester.widget<Badge>(find.byType(Badge));
      expect(selo.isLabelVisible, isFalse);
    });
  });

  group('sair da tela durante a marcação', () {
    testWidgets('avaliação (go ao boletim): o selo é atualizado quando o POST '
        'termina, mesmo sem a tela', (tester) async {
      var naoLidas = 1;
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoContar = (() async => naoLidas)
        ..aoListar = ((_) async =>
            pagina([notif(9, entidadeId: 5, entidadeTipo: 'Avaliacao')]))
        ..aoMarcarLida = ((_) async {
          await espera.future;
          naoLidas = 0;
        });
      final app = await abrirNotificacoes(
        tester,
        repo,
        inicial: '/aluno/boletim',
      );
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();
      // A tela já saiu (go ao boletim) e o POST ainda não voltou.
      expect(rotaDoTopo(app.router), '/aluno/boletim');
      expect(find.text('Titulo 9'), findsNothing);

      espera.complete();
      await tester.pumpAndSettle();

      expect(repo.marcadasLidas, [9]);
      expect(find.text('1'), findsNothing);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    });

    testWidgets('naoEncontrado ignorado também atualiza o selo sem a tela', (
      tester,
    ) async {
      var naoLidas = 1;
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoContar = (() async => naoLidas)
        ..aoListar = ((_) async => pagina([notif(9)]))
        ..aoMarcarLida = ((_) async {
          await espera.future;
          naoLidas = 0;
          throw erroApp(AppErrorCode.naoEncontrado);
        });
      await abrirNotificacoes(tester, repo, inicial: '/aluno/boletim');

      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      espera.complete();
      await tester.pumpAndSettle();
      expect(find.text('1'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('sair durante "Marcar todas" atualiza o selo ao terminar', (
      tester,
    ) async {
      var naoLidas = 2;
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoContar = (() async => naoLidas)
        ..aoListar = ((_) async => pagina([notif(2), notif(1)]))
        ..aoMarcarTodas = (() async {
          await espera.future;
          naoLidas = 0;
        });
      await abrirNotificacoes(tester, repo, inicial: '/aluno/boletim');
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_marcarTodas));
      await tester.pump();
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      espera.complete();
      await tester.pumpAndSettle();

      expect(repo.marcarTodasChamadas, 1);
      expect(find.text('2'), findsNothing);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    });

    testWidgets('a troca de identidade durante a marcação não aplica a lista '
        'antiga ao usuário novo', (tester) async {
      final espera = Completer<void>();
      var usuario = 'A';
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => usuario == 'A'
            ? pagina([notif(2, titulo: 'Titulo A')])
            : pagina([notif(9, titulo: 'Titulo B')]))
        ..aoMarcarTodas = (() => espera.future);
      final app = await abrirNotificacoes(tester, repo);

      await tester.tap(find.text(_marcarTodas));
      await tester.pump();
      usuario = 'B';
      app.auth.definir(
        Autenticado(sessaoDeTeste(outros: const [])).copyOutroContexto(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Titulo B'), findsOneWidget);

      espera.complete();
      await tester.pumpAndSettle();

      // A lista do usuário B continua com a marca de não lida.
      expect(find.text('Titulo B'), findsOneWidget);
      expect(_naoLida(9), findsOneWidget);
    });
  });

  group('toque duplo com destino', () {
    testWidgets('empilha uma só tela e marca uma só vez', (tester) async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([
          notif(9, entidadeId: 77, entidadeTipo: 'SolicitacaoAluno'),
        ]));
      final app = await abrirNotificacoes(tester, repo);

      // Dois toques no mesmo quadro (sem renderizar entre eles).
      await tester.tap(find.text('Titulo 9'));
      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();

      expect(repo.marcadasLidas, [9]);
      expect(find.text('detalhe da solicitacao 77'), findsOneWidget);
      app.router.pop();
      await tester.pumpAndSettle();
      // Só havia uma tela empilhada: voltou direto às notificações.
      expect(rotaDoTopo(app.router), '/notificacoes');
      expect(find.text('detalhe da solicitacao 77'), findsNothing);

      // Depois de voltar, tocar de novo navega (a guarda foi liberada).
      await tester.tap(find.text('Titulo 9'));
      await tester.pumpAndSettle();
      expect(rotaDoTopo(app.router), '/aluno/solicitacoes/77');
    });
  });

  group('navegação', () {
    testWidgets('voltar da barra retorna à casca', (tester) async {
      final repo = FakeNotificacoesRepository();
      final app = await abrirNotificacoes(
        tester,
        repo,
        inicial: '/aluno/boletim',
      );
      await tester.tap(find.byTooltip('Notificações'));
      await tester.pumpAndSettle();
      expect(rotaDoTopo(app.router), '/notificacoes');

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(rotaDoTopo(app.router), '/aluno/boletim');
    });

    testWidgets('sem pilha (link direto), voltar vai ao boletim', (
      tester,
    ) async {
      final repo = FakeNotificacoesRepository();
      final app = await abrirNotificacoes(tester, repo);
      expect(app.router.canPop(), isFalse);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();
      expect(rotaDoTopo(app.router), '/aluno/boletim');
    });
  });

  group('troca de identidade', () {
    testWidgets('a lista do usuário anterior some e é buscada de novo', (
      tester,
    ) async {
      var usuario = 'A';
      final repo = FakeNotificacoesRepository()
        ..aoListar = (_) async => usuario == 'A'
            ? pagina([notif(2, titulo: 'Titulo A')])
            : pagina([notif(9, titulo: 'Titulo B')]);
      final app = await abrirNotificacoes(tester, repo);
      expect(find.text('Titulo A'), findsOneWidget);

      usuario = 'B';
      app.auth.definir(
        Autenticado(sessaoDeTeste(outros: const [])).copyOutroContexto(),
      );
      await tester.pumpAndSettle();

      expect(find.text('Titulo A'), findsNothing);
      expect(find.text('Titulo B'), findsOneWidget);
      expect(repo.listarChamadas, [null, null]);
    });
  });
}

extension on Autenticado {
  /// Mesmo usuário em outro contexto (outra instituição): muda a identidade.
  Autenticado copyOutroContexto() => Autenticado(
    SessaoApp(
      accessToken: sessao.accessToken,
      accessTokenExpiraEm: sessao.accessTokenExpiraEm,
      refreshToken: sessao.refreshToken,
      refreshTokenExpiraEm: sessao.refreshTokenExpiraEm,
      deveTrocarSenha: false,
      contextoAtual: const ContextoApp(
        instituicaoId: 2,
        nomeInstituicao: 'Outra Escola',
        perfil: PerfilApp.aluno,
      ),
      contextosDisponiveis: const [],
    ),
  );
}
