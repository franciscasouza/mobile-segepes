import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/notificacao.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/notificacoes/notificacoes_providers.dart';

import '../../support/fake_auth_controller.dart';
import '../../support/notificacoes_harness.dart';

void main() {
  group('destinoDaNotificacao', () {
    test('solicitação com id vai ao detalhe da solicitação', () {
      expect(
        destinoDaNotificacao(
          notif(1, entidadeId: 42, entidadeTipo: 'SolicitacaoAluno'),
        ),
        '/aluno/solicitacoes/42',
      );
    });

    test('solicitação com id nulo, zero ou negativo não tem destino', () {
      for (final id in [null, 0, -1]) {
        expect(
          destinoDaNotificacao(
            notif(1, entidadeId: id, entidadeTipo: 'SolicitacaoAluno'),
          ),
          isNull,
          reason: '$id',
        );
      }
    });

    test('avaliação vai ao boletim (com ou sem id)', () {
      expect(
        destinoDaNotificacao(
          notif(1, entidadeId: 7, entidadeTipo: 'Avaliacao'),
        ),
        '/aluno/boletim',
      );
      expect(
        destinoDaNotificacao(notif(1, entidadeTipo: 'Avaliacao')),
        '/aluno/boletim',
      );
    });

    test('qualquer outra coisa, ou solicitação sem id, não tem destino', () {
      expect(destinoDaNotificacao(notif(1)), isNull);
      expect(
        destinoDaNotificacao(notif(1, entidadeId: 3, entidadeTipo: 'Nota')),
        isNull,
      );
      expect(
        destinoDaNotificacao(notif(1, entidadeTipo: 'SolicitacaoAluno')),
        isNull,
      );
      expect(
        destinoDaNotificacao(notif(1, entidadeId: 3, entidadeTipo: '')),
        isNull,
      );
    });
  });

  group('notificacoesNaoLidasProvider', () {
    ProviderContainer criar(FakeNotificacoesRepository repo) {
      final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
      final c = ProviderContainer(
        overrides: [
          notificacoesRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(() => auth),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('lê a contagem do servidor', () async {
      final repo = FakeNotificacoesRepository()..aoContar = () async => 5;
      final c = criar(repo);
      expect(await c.read(notificacoesNaoLidasProvider.future), 5);
    });

    test('o usuário B nunca vê a contagem do A', () async {
      final repo = FakeNotificacoesRepository()..aoContar = () async => 5;
      final c = criar(repo);
      c.listen(notificacoesNaoLidasProvider, (_, _) {});
      await c.read(notificacoesNaoLidasProvider.future);

      final espera = Completer<int>();
      repo.aoContar = () => espera.future;
      (c.read(authControllerProvider.notifier) as FakeAuthController).definir(
        Autenticado(
          SessaoApp(
            accessToken: 'x',
            accessTokenExpiraEm: DateTime.utc(2030),
            refreshToken: 'y',
            refreshTokenExpiraEm: DateTime.utc(2030),
            deveTrocarSenha: false,
            contextoAtual: const ContextoApp(
              instituicaoId: 2,
              nomeInstituicao: 'Outra Escola',
              perfil: PerfilApp.aluno,
            ),
            contextosDisponiveis: const [],
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final valor = c.read(notificacoesNaoLidasProvider);
      // Reconstruída por mudança de identidade (não por "puxar"): o valor
      // anterior não pode ser tratado como o do usuário novo.
      expect(valor.isLoading, isTrue);
      expect(valor.isReloading, isTrue);
      expect(valor.isRefreshing, isFalse);

      espera.complete(1);
      expect(await c.read(notificacoesNaoLidasProvider.future), 1);
    });

    test('não consulta a API sem sessão de aluno', () async {
      final repo = FakeNotificacoesRepository()..aoContar = () async => 5;
      final auth = FakeAuthController(const NaoAutenticado());
      final c = ProviderContainer(
        overrides: [
          notificacoesRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(() => auth),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(notificacoesNaoLidasProvider.future), 0);
      expect(repo.contagemChamadas, 0);
    });

    test('erro vira AsyncError (a casca não mostra número)', () async {
      final repo = FakeNotificacoesRepository()
        ..aoContar = () async =>
            throw const AppException(code: AppErrorCode.offline, message: 'x');
      final c = criar(repo);
      c.listen(notificacoesNaoLidasProvider, (_, _) {});
      await expectLater(
        c.read(notificacoesNaoLidasProvider.future),
        throwsA(isA<AppException>()),
      );
      expect(c.read(notificacoesNaoLidasProvider).hasError, isTrue);
      // Sem repetição automática.
      expect(repo.contagemChamadas, 1);
    });
  });

  group('notificacoesProvider (chamadas diretas)', () {
    Future<ProviderContainer> criar(FakeNotificacoesRepository repo) async {
      final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
      final c = ProviderContainer(
        overrides: [
          notificacoesRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(() => auth),
        ],
      );
      addTearDown(c.dispose);
      c.listen(notificacoesProvider, (_, _) {});
      await c.read(notificacoesProvider.future);
      return c;
    }

    test('carregarMais simultâneo faz uma só busca', () async {
      final espera = Completer<NotificacoesPagina>();
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) => antes == null
            ? Future.value(pagina([notif(3)], proximo: 3))
            : espera.future;
      final c = await criar(repo);
      final notifier = c.read(notificacoesProvider.notifier);

      final a = notifier.carregarMais();
      final b = notifier.carregarMais();
      espera.complete(pagina([notif(2)]));
      await Future.wait([a, b]);

      expect(repo.listarChamadas, [null, 3]);
      expect(c.read(notificacoesProvider).requireValue.itens.map((n) => n.id), [
        3,
        2,
      ]);
    });

    test('marcarTodasComoLidas simultâneo faz uma só chamada', () async {
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([notif(3)]))
        ..aoMarcarTodas = (() => espera.future);
      final c = await criar(repo);
      final notifier = c.read(notificacoesProvider.notifier);

      final a = notifier.marcarTodasComoLidas();
      final b = notifier.marcarTodasComoLidas();
      espera.complete();
      await Future.wait([a, b]);

      expect(repo.marcarTodasChamadas, 1);
      expect(c.read(notificacoesProvider).requireValue.temNaoLidas, isFalse);
    });

    test('marcarLida simultâneo do mesmo id faz uma só chamada', () async {
      final espera = Completer<void>();
      final repo = FakeNotificacoesRepository()
        ..aoListar = ((_) async => pagina([notif(3)]))
        ..aoMarcarLida = ((_) => espera.future);
      final c = await criar(repo);
      final notifier = c.read(notificacoesProvider.notifier);

      final a = notifier.marcarLida(3);
      final b = notifier.marcarLida(3);
      espera.complete();
      await Future.wait([a, b]);

      expect(repo.marcadasLidas, [3]);
    });

    test('a lista fica em id decrescente e sem repetidos ao mesclar', () async {
      final repo = FakeNotificacoesRepository()
        ..aoListar = (antes) async => antes == null
            ? pagina([notif(30), notif(10)], proximo: 10)
            : pagina([notif(20), notif(10), notif(5)]);
      final c = await criar(repo);
      await c.read(notificacoesProvider.notifier).carregarMais();

      expect(c.read(notificacoesProvider).requireValue.itens.map((n) => n.id), [
        30,
        20,
        10,
        5,
      ]);
    });
  });
}
