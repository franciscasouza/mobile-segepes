import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacoes_page.dart';

import '../../support/fake_aluno_repository.dart';
import '../../support/solicitacoes_harness.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('lista como veio: protocolo, tipo e rótulo do status', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async => [
        resumo(
          30,
          protocolo: '20261210-30',
          tipo: 'HistoricoEscolarOficial',
          status: 'EmAnalise',
        ),
        resumo(20, protocolo: '20261205-20', tipo: 'Outros', status: 'Pronto'),
        resumo(
          10,
          protocolo: '20261201-10',
          tipo: 'SegundaViaDeclaracao',
          status: 'Pendente',
        ),
      ];
    await abrirSolicitacoes(tester, repo);

    final protocolos = [
      for (final t in tester.widgetList<Text>(
        find.textContaining('Protocolo '),
      ))
        t.data ?? '',
    ];
    expect(protocolos, hasLength(3));
    expect(protocolos[0], contains('20261210-30'));
    expect(protocolos[1], contains('20261205-20'));
    expect(protocolos[2], contains('20261201-10'));
    expect(find.text('Histórico escolar oficial'), findsOneWidget);
    expect(find.text('Segunda via de declaração'), findsOneWidget);
    expect(find.text('Em análise'), findsOneWidget);
    expect(find.text('Pronto'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);
    expect(repo.solicitacoesChamadas, 1);
  });

  testWidgets('status e tipo desconhecidos mostram o texto cru', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async => [
        resumo(1, tipo: 'TipoNovoDoServidor', status: 'StatusNovo'),
      ];
    await abrirSolicitacoes(tester, repo);

    expect(find.text('StatusNovo'), findsOneWidget);
    expect(find.text('TipoNovoDoServidor'), findsOneWidget);
  });

  testWidgets('vazia: "Você ainda não fez solicitações."', (tester) async {
    await abrirSolicitacoes(tester, FakeAlunoRepository());

    expect(find.text('Você ainda não fez solicitações.'), findsOneWidget);
    // O botão de nova solicitação continua disponível.
    expect(find.text('Nova solicitação'), findsOneWidget);
  });

  testWidgets('offline: ErrorView com "Tentar novamente" (sem cache)', (
    tester,
  ) async {
    var falhar = true;
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async {
        if (falhar) throw erroApp(AppErrorCode.offline);
        return [resumo(7, protocolo: '20261201-7')];
      };
    await abrirSolicitacoes(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(find.textContaining('20261201-7'), findsNothing);

    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(repo.solicitacoesChamadas, 2);
    expect(find.byType(ErrorView), findsNothing);
    expect(find.textContaining('20261201-7'), findsOneWidget);
  });

  testWidgets('sessão inválida: nenhuma mensagem de erro na tela', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async =>
          throw erroApp(AppErrorCode.sessaoInvalida, 'Sessão inválida.');
    await abrirSolicitacoes(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Sessão inválida.'), findsNothing);
    expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
    expect(find.text('Tentar novamente'), findsNothing);
  });

  testWidgets('é aba: sem Scaffold nem AppBar próprios', (tester) async {
    await abrirSolicitacoes(tester, FakeAlunoRepository());

    final dentro = find.descendant(
      of: find.byType(SolicitacoesPage),
      matching: find.byType(Scaffold),
    );
    expect(dentro, findsNothing);
    expect(
      find.descendant(
        of: find.byType(SolicitacoesPage),
        matching: find.byType(AppBar),
      ),
      findsNothing,
    );
  });

  testWidgets('puxar para atualizar refaz a busca', (tester) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async => [resumo(1)];
    await abrirSolicitacoes(tester, repo);
    expect(repo.solicitacoesChamadas, 1);

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(repo.solicitacoesChamadas, 2);
  });

  testWidgets('linhas com o mesmo id (e atualização) não quebram', (
    tester,
  ) async {
    var rodada = 0;
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async {
        rodada++;
        return [
          resumo(5, protocolo: 'DUP-$rodada'),
          resumo(5, protocolo: 'DUP-$rodada'),
          resumo(5, protocolo: 'DUP-$rodada'),
        ];
      };
    await abrirSolicitacoes(tester, repo);
    expect(find.text('Protocolo DUP-1', skipOffstage: false), findsNWidgets(3));

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Protocolo DUP-2', skipOffstage: false), findsNWidgets(3));
  });

  testWidgets(
    'tocar numa linha abre o detalhe; "Nova solicitação" abre a nova',
    (tester) async {
      final repo = FakeAlunoRepository();
      repo.aoBuscarSolicitacoes = () async => [resumo(9001, status: 'Pronto')];
      repo.aoBuscarSolicitacao = (_) async => detalhe();
      final h = await abrirSolicitacoes(tester, repo);

      await tester.tap(find.textContaining('20261201-9001'));
      await tester.pumpAndSettle();
      expect(rotaAtual(h.router), '/aluno/solicitacoes/9001');
      expect(repo.detalheChamadas, [9001]);

      h.router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nova solicitação'));
      await tester.pumpAndSettle();
      expect(rotaAtual(h.router), '/aluno/solicitacoes/nova');
    },
  );

  testWidgets('carregando mostra o indicador antes da resposta', (
    tester,
  ) async {
    final c = Completer<List<dynamic>>();
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacoes = () async {
        await c.future;
        return [];
      };
    await abrirSolicitacoes(tester, repo, assentar: false);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    c.complete([]);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
