import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/data/models/dispositivo.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/conta/conta_providers.dart';

import '../../support/conta_harness.dart';
import '../../support/fake_auth_controller.dart';

AppException erroApp(
  AppErrorCode code, [
  String message = 'Mensagem do app.',
]) => AppException(code: code, message: message);

final _escolaA = contextoDe(1, 'Escola Alfa');
final _escolaB = contextoDe(2, 'Escola Beta');
final _profB = contextoDe(2, 'Escola Beta', PerfilApp.professor);

Finder _contexto(int i) => find.byKey(ValueKey('contexto-$i'));
Finder _dispositivo(int i) => find.byKey(ValueKey('dispositivo-$i'));
Finder _preferencia(int i) => find.byKey(ValueKey('preferencia-$i'));
Finder _revogar(int i) => find.byKey(ValueKey('revogar-dispositivo-$i'));

bool _ligada(WidgetTester tester, int i) =>
    tester.widget<SwitchListTile>(_preferencia(i)).value;

bool _habilitada(WidgetTester tester, int i) =>
    tester.widget<SwitchListTile>(_preferencia(i)).onChanged != null;

FakeMeApi _meCom(List<ContextoApp> contextos, {ContextoApp? atual}) =>
    FakeMeApi(
      () async =>
          meDeTeste(atual: atual ?? contextos.first, disponiveis: contextos),
    );

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('estrutura', () {
    testWidgets('Scaffold próprio com título e botão de voltar', (
      tester,
    ) async {
      final c = await abrirConta(tester, empilhar: true);

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('tela do boletim'), findsNothing);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      expect(find.text('tela do boletim'), findsOneWidget);
      expect(c.router.canPop(), isFalse);
    });

    testWidgets('sem pilha, voltar leva ao boletim', (tester) async {
      await abrirConta(tester);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      expect(find.text('tela do boletim'), findsOneWidget);
    });

    testWidgets('rodapé mostra a versão do app e nada pessoal', (tester) async {
      await abrirConta(tester, versao: '3.2.1');

      expect(find.text('Versão 3.2.1'), findsOneWidget);
    });

    testWidgets('não oferece trocar a senha', (tester) async {
      await abrirConta(tester);

      expect(find.textContaining('senha', findRichText: true), findsNothing);
    });
  });

  group('pessoa', () {
    testWidgets('nome e CPF mascarado exatamente como o servidor mandou', (
      tester,
    ) async {
      final me = FakeMeApi(
        () async =>
            meDeTeste(nome: 'Maria Fictícia', cpfMascarado: '***.***.***-42'),
      );
      await abrirConta(tester, me: me);

      expect(find.text('Maria Fictícia'), findsOneWidget);
      expect(find.text('***.***.***-42'), findsOneWidget);
    });

    testWidgets('erro ao carregar o me: tentar de novo recarrega; as outras '
        'seções seguem', (tester) async {
      var falhar = true;
      final me = FakeMeApi(() async {
        if (falhar) throw erroApp(AppErrorCode.offline);
        return meDeTeste(nome: 'Maria Fictícia');
      });
      final repo = FakeContaRepository()
        ..aoListarPreferencias = () async => preferenciasPadrao();
      await abrirConta(tester, me: me, repo: repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Nota lançada'), findsOneWidget);

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Maria Fictícia'), findsOneWidget);
      expect(me.chamadas, 2);
    });

    testWidgets('erro não repetível não oferece tentar de novo', (
      tester,
    ) async {
      final me = FakeMeApi(
        () async => throw erroApp(AppErrorCode.semPermissao),
      );
      await abrirConta(tester, me: me);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('sessão inválida não desenha erro', (tester) async {
      final me = FakeMeApi(
        () async => throw erroApp(AppErrorCode.sessaoInvalida),
      );
      await abrirConta(tester, me: me);

      expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
    });

    testWidgets(
      'troca de identidade recarrega e nunca mostra a pessoa anterior',
      (tester) async {
        var chamada = 0;
        final segundo = Completer<MeApp>();
        final me = FakeMeApi(() {
          chamada++;
          return chamada == 1
              ? Future.value(meDeTeste(nome: 'Pessoa A'))
              : segundo.future;
        });
        final c = await abrirConta(tester, me: me);
        expect(find.text('Pessoa A'), findsOneWidget);

        c.auth.definir(
          Autenticado(
            sessaoDeTeste(perfil: PerfilApp.professor, outros: [_escolaB]),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Pessoa A'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsWidgets);

        segundo.complete(meDeTeste(nome: 'Pessoa B'));
        await tester.pumpAndSettle();
        expect(find.text('Pessoa B'), findsOneWidget);
        expect(me.chamadas, 2);
      },
    );
  });

  group('contexto', () {
    testWidgets('lista os disponíveis e marca o atual', (tester) async {
      await abrirConta(tester, me: _meCom([_escolaA, _escolaB, _profB]));

      expect(find.text('Escola Alfa'), findsOneWidget);
      expect(find.text('Professor'), findsOneWidget);
      expect(
        find.descendant(of: _contexto(0), matching: find.text('Atual')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _contexto(1), matching: find.text('Atual')),
        findsNothing,
      );
      expect(
        find.descendant(of: _contexto(2), matching: find.text('Atual')),
        findsNothing,
      );
    });

    testWidgets('escolher outro chama trocarContexto uma vez', (tester) async {
      final c = await abrirConta(tester, me: _meCom([_escolaA, _escolaB]));

      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();

      expect(c.auth.contextosTrocados, [_escolaB]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('escolher o atual não faz nada', (tester) async {
      final c = await abrirConta(tester, me: _meCom([_escolaA, _escolaB]));

      await tester.tap(_contexto(0));
      await tester.pumpAndSettle();

      expect(c.auth.contextosTrocados, isEmpty);
    });

    testWidgets('perfil desconhecido não é oferecido', (tester) async {
      final me = _meCom([
        _escolaA,
        contextoDe(3, 'Escola Gama', PerfilApp.desconhecido),
      ]);
      await abrirConta(tester, me: me);

      expect(find.text('Escola Gama'), findsNothing);
    });

    testWidgets('com a troca em andamento a lista fica desabilitada '
        '(nada de troca dupla)', (tester) async {
      final c = await abrirConta(
        tester,
        me: _meCom([_escolaA, _escolaB, _profB]),
      );
      c.auth.segurarAcao = Completer<void>();

      await tester.tap(_contexto(1));
      await tester.pump();
      await tester.tap(_contexto(2));
      await tester.pump();
      await tester.tap(_contexto(1));
      await tester.pump();

      expect(c.auth.contextosTrocados, [_escolaB]);

      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
      await tester.tap(_contexto(2));
      await tester.pumpAndSettle();

      expect(c.auth.contextosTrocados, [_escolaB, _profB]);
    });

    testWidgets('perfilNaoDisponivel: mostra a message uma vez e recarrega o '
        'me', (tester) async {
      var chamada = 0;
      final me = FakeMeApi(() async {
        chamada++;
        return chamada == 1
            ? meDeTeste(atual: _escolaA, disponiveis: [_escolaA, _escolaB])
            : meDeTeste(atual: _escolaA, disponiveis: [_escolaA]);
      });
      final c = await abrirConta(tester, me: me);
      c.auth.erroNaTroca = erroApp(
        AppErrorCode.perfilNaoDisponivel,
        'Perfil indisponível agora.',
      );

      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();

      expect(find.text('Perfil indisponível agora.'), findsOneWidget);
      expect(me.chamadas, 2);
      expect(find.text('Escola Beta'), findsNothing);
      expect(_contexto(1), findsNothing);
    });

    testWidgets('falha fechada do controlador (sessão encerrada): nada '
        'extra na tela', (tester) async {
      final c = await abrirConta(tester, me: _meCom([_escolaA, _escolaB]));
      c.auth
        ..erroNaTroca = erroApp(AppErrorCode.erroInterno, 'Entre novamente.')
        ..estadoNaFalhaDaTroca = const NaoAutenticado(
          mensagem: 'Entre novamente.',
        );

      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Entre novamente.'), findsNothing);
    });

    testWidgets('erro de rede na troca: aviso uma vez e a lista volta a '
        'funcionar', (tester) async {
      final c = await abrirConta(tester, me: _meCom([_escolaA, _escolaB]));
      c.auth.erroNaTroca = erroApp(AppErrorCode.offline);

      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sem conexão com a internet. Verifique sua rede e tente novamente.',
        ),
        findsOneWidget,
      );

      c.auth.erroNaTroca = null;
      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();
      expect(c.auth.contextosTrocados.length, 2);
    });

    testWidgets('sessão inválida na troca não vira aviso', (tester) async {
      final c = await abrirConta(tester, me: _meCom([_escolaA, _escolaB]));
      c.auth.erroNaTroca = erroApp(AppErrorCode.sessaoInvalida);

      await tester.tap(_contexto(1));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('contextos repetidos (mesmo id): sem erro, com atualização', (
      tester,
    ) async {
      var lista = [
        _escolaA,
        contextoDe(2, 'Escola Beta'),
        contextoDe(2, 'Escola Beta'),
      ];
      final me = FakeMeApi(
        () async => meDeTeste(atual: _escolaA, disponiveis: lista),
      );
      await abrirConta(tester, me: me);

      expect(find.text('Escola Beta'), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      lista = [
        contextoDe(2, 'Escola Beta'),
        contextoDe(2, 'Escola Beta'),
        contextoDe(2, 'Escola Beta', PerfilApp.professor),
        _escolaA,
      ];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      container.invalidate(meProvider);
      await tester.pumpAndSettle();

      expect(find.text('Escola Beta'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });

  group('dispositivos', () {
    FakeContaRepository comDispositivos(List<Dispositivo> Function() f) =>
        FakeContaRepository()..aoListarDispositivos = () async => f();

    testWidgets('destaca "Este aparelho" (pela marca do servidor) e só ele '
        'não tem revogar', (tester) async {
      final repo = comDispositivos(
        () => [
          dispositivo(7, modelo: 'Modelo Um'),
          dispositivo(9, modelo: 'Modelo Dois', esteAparelho: true),
        ],
      );
      await abrirConta(tester, repo: repo);

      expect(find.text('Modelo Um'), findsOneWidget);
      expect(find.text('Modelo Dois'), findsOneWidget);
      expect(find.text('Este aparelho'), findsOneWidget);
      expect(
        find.descendant(
          of: _dispositivo(1),
          matching: find.text('Este aparelho'),
        ),
        findsOneWidget,
      );
      expect(_revogar(0), findsOneWidget);
      expect(_revogar(1), findsNothing);
      expect(find.textContaining('Sair'), findsWidgets);
    });

    testWidgets('revogar outro: confirma, chama e recarrega a lista', (
      tester,
    ) async {
      var lista = [
        dispositivo(7, modelo: 'Modelo Um'),
        dispositivo(9, modelo: 'Modelo Dois', esteAparelho: true),
      ];
      final repo = comDispositivos(() => lista);
      await abrirConta(tester, repo: repo);

      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(repo.revogados, isEmpty);

      lista = [lista[1]];
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pumpAndSettle();

      expect(repo.revogados, [7]);
      expect(repo.dispositivosChamadas, 2);
      expect(find.text('Modelo Um'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('cancelar a confirmação não revoga', (tester) async {
      final repo = comDispositivos(
        () => [dispositivo(7), dispositivo(9, esteAparelho: true)],
      );
      await abrirConta(tester, repo: repo);

      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();

      expect(repo.revogados, isEmpty);
      expect(repo.dispositivosChamadas, 1);
    });

    testWidgets('guarda por aparelho: enquanto revoga, o botão fica '
        'desabilitado', (tester) async {
      final repo = comDispositivos(
        () => [
          dispositivo(7),
          dispositivo(8),
          dispositivo(9, esteAparelho: true),
        ],
      );
      final segura = Completer<void>();
      repo.aoRevogar = (_) => segura.future;
      await abrirConta(tester, repo: repo);

      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pump();

      expect(tester.widget<IconButton>(_revogar(0)).onPressed, isNull);
      // O outro aparelho continua livre.
      expect(tester.widget<IconButton>(_revogar(1)).onPressed, isNotNull);

      segura.complete();
      await tester.pumpAndSettle();
      expect(repo.revogados, [7]);
    });

    testWidgets('naoEncontrado ao revogar: só recarrega, sem aviso', (
      tester,
    ) async {
      var lista = [dispositivo(7), dispositivo(9, esteAparelho: true)];
      final repo = comDispositivos(() => lista)
        ..aoRevogar = (_) async => throw erroApp(AppErrorCode.naoEncontrado);
      await abrirConta(tester, repo: repo);

      lista = [lista[1]];
      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(repo.dispositivosChamadas, 2);
      expect(_revogar(0), findsNothing);
    });

    testWidgets('outro erro: aviso uma vez; a lista não muda e o botão '
        'volta', (tester) async {
      final repo = comDispositivos(
        () => [dispositivo(7), dispositivo(9, esteAparelho: true)],
      )..aoRevogar = (_) async => throw erroApp(AppErrorCode.offline);
      await abrirConta(tester, repo: repo);

      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sem conexão com a internet. Verifique sua rede e tente novamente.',
        ),
        findsOneWidget,
      );
      expect(repo.dispositivosChamadas, 1);
      expect(tester.widget<IconButton>(_revogar(0)).onPressed, isNotNull);
    });

    testWidgets('sessão inválida ao revogar não vira aviso', (tester) async {
      final repo = comDispositivos(
        () => [dispositivo(7), dispositivo(9, esteAparelho: true)],
      )..aoRevogar = (_) async => throw erroApp(AppErrorCode.sessaoInvalida);
      await abrirConta(tester, repo: repo);

      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('erro de carga: tentar de novo recarrega só a seção', (
      tester,
    ) async {
      var falhar = true;
      final repo = FakeContaRepository()
        ..aoListarDispositivos = () async {
          if (falhar) throw erroApp(AppErrorCode.erroInterno);
          return [dispositivo(9, modelo: 'Modelo Dois', esteAparelho: true)];
        };
      await abrirConta(tester, repo: repo);

      expect(
        find.text('Algo deu errado do nosso lado. Tente novamente.'),
        findsOneWidget,
      );
      expect(find.text('Pessoa Teste'), findsOneWidget);

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Modelo Dois'), findsOneWidget);
    });

    testWidgets('lista vazia', (tester) async {
      await abrirConta(tester, repo: comDispositivos(() => []));

      expect(find.text('Nenhum aparelho conectado.'), findsOneWidget);
    });

    testWidgets('ids repetidos: linhas independentes, sem erro, com '
        'atualização', (tester) async {
      var lista = [
        dispositivo(5, modelo: 'Modelo Um'),
        dispositivo(5, modelo: 'Modelo Dois'),
        dispositivo(9, modelo: 'Modelo Tres', esteAparelho: true),
      ];
      final repo = comDispositivos(() => lista);
      final c = await abrirConta(tester, repo: repo);

      expect(find.text('Modelo Um'), findsOneWidget);
      expect(find.text('Modelo Dois'), findsOneWidget);
      expect(tester.takeException(), isNull);

      lista = [
        dispositivo(5, modelo: 'Modelo Dois'),
        dispositivo(5, modelo: 'Modelo Um'),
        dispositivo(5, modelo: 'Modelo Cinco'),
        dispositivo(9, modelo: 'Modelo Tres', esteAparelho: true),
      ];
      c.container.invalidate(dispositivosProvider);
      await tester.pumpAndSettle();

      expect(find.text('Modelo Cinco'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('preferências de push', () {
    testWidgets('as 3 com rótulos em pt-BR, como o servidor devolveu', (
      tester,
    ) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = () async => [
          preferencia('SolicitacaoAtualizada'),
          preferencia('NotaLancada', ativo: false),
          preferencia('AvisoInstitucional'),
        ];
      await abrirConta(tester, repo: repo);

      expect(find.text('Atualização de solicitações'), findsOneWidget);
      expect(find.text('Nota lançada'), findsOneWidget);
      expect(find.text('Avisos da instituição'), findsOneWidget);
      expect(_ligada(tester, 0), isTrue);
      expect(_ligada(tester, 1), isFalse);
      expect(_ligada(tester, 2), isTrue);
    });

    testWidgets('tipo desconhecido aparece com o texto cru', (tester) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = () async => [
          preferencia('NotaLancada'),
          preferencia('TipoNovoDoServidor', ativo: false),
        ];
      await abrirConta(tester, repo: repo);

      expect(find.text('TipoNovoDoServidor'), findsOneWidget);
      expect(_ligada(tester, 1), isFalse);
    });

    testWidgets('alternar chama o PUT e mantém o novo valor', (tester) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = () async => preferenciasPadrao();
      await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(1));
      await tester.pumpAndSettle();

      expect(repo.definidas, [(tipo: 'NotaLancada', ativo: false)]);
      expect(_ligada(tester, 1), isFalse);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(_preferencia(1));
      await tester.pumpAndSettle();
      expect(repo.definidas.last, (tipo: 'NotaLancada', ativo: true));
      expect(_ligada(tester, 1), isTrue);
    });

    testWidgets('falha reverte o interruptor e avisa uma vez', (tester) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = (() async => preferenciasPadrao())
        ..aoDefinir = (_, _) async => throw erroApp(AppErrorCode.offline);
      await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(0));
      await tester.pumpAndSettle();

      expect(_ligada(tester, 0), isTrue);
      expect(_habilitada(tester, 0), isTrue);
      expect(
        find.text(
          'Sem conexão com a internet. Verifique sua rede e tente novamente.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('requisição inválida mostra a message do servidor', (
      tester,
    ) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = (() async => preferenciasPadrao())
        ..aoDefinir = (_, _) async => throw erroApp(
          AppErrorCode.requisicaoInvalida,
          'Tipo de notificação inválido.',
        );
      await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(2));
      await tester.pumpAndSettle();

      expect(find.text('Tipo de notificação inválido.'), findsOneWidget);
      expect(_ligada(tester, 2), isTrue);
    });

    testWidgets('sessão inválida reverte sem aviso', (tester) async {
      final repo = FakeContaRepository()
        ..aoListarPreferencias = (() async => preferenciasPadrao())
        ..aoDefinir = (_, _) async =>
            throw erroApp(AppErrorCode.sessaoInvalida);
      await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(0));
      await tester.pumpAndSettle();

      expect(_ligada(tester, 0), isTrue);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('durante a gravação o interruptor muda na hora e fica '
        'desabilitado; os outros seguem livres', (tester) async {
      final segura = Completer<void>();
      final repo = FakeContaRepository()
        ..aoListarPreferencias = (() async => preferenciasPadrao())
        ..aoDefinir = (_, _) => segura.future;
      await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(0));
      await tester.pump();

      expect(_ligada(tester, 0), isFalse);
      expect(_habilitada(tester, 0), isFalse);
      expect(_habilitada(tester, 1), isTrue);

      await tester.tap(_preferencia(0), warnIfMissed: false);
      await tester.pump();
      expect(repo.definidas.length, 1);

      segura.complete();
      await tester.pumpAndSettle();
      expect(_habilitada(tester, 0), isTrue);
      expect(_ligada(tester, 0), isFalse);
    });

    testWidgets('recarga no meio: a volta de uma falha antiga não desfaz o '
        'dado novo', (tester) async {
      final segura = Completer<void>();
      var lista = preferenciasPadrao();
      final repo = FakeContaRepository()
        ..aoListarPreferencias = (() async => lista)
        ..aoDefinir = (_, _) => segura.future;
      final c = await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(0));
      await tester.pump();

      // O servidor passou a ter o tipo desligado (por exemplo, outro app).
      lista = [
        preferencia('SolicitacaoAtualizada', ativo: false),
        preferencia('NotaLancada'),
        preferencia('AvisoInstitucional'),
      ];
      c.container.invalidate(preferenciasProvider);
      await tester.pumpAndSettle();
      expect(_ligada(tester, 0), isFalse);

      segura.completeError(erroApp(AppErrorCode.offline));
      await tester.pumpAndSettle();

      expect(_ligada(tester, 0), isFalse);
      expect(_habilitada(tester, 0), isTrue);
    });

    testWidgets('erro de carga: tentar de novo', (tester) async {
      var falhar = true;
      final repo = FakeContaRepository()
        ..aoListarPreferencias = () async {
          if (falhar) throw erroApp(AppErrorCode.offline);
          return preferenciasPadrao();
        };
      await abrirConta(tester, repo: repo);

      expect(find.text('Nota lançada'), findsNothing);
      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Nota lançada'), findsOneWidget);
    });
  });

  group('sair', () {
    testWidgets('pede confirmação e chama sair()', (tester) async {
      final c = await abrirConta(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(c.auth.sairChamadas, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Sair'));
      await tester.pumpAndSettle();

      expect(c.auth.sairChamadas, 1);
    });

    testWidgets('depois de sair não chama a API de novo (sem token)', (
      tester,
    ) async {
      final c = await abrirConta(tester);
      expect(c.me.chamadas, 1);
      expect(c.repo.dispositivosChamadas, 1);
      expect(c.repo.preferenciasChamadas, 1);

      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sair'));
      await tester.pumpAndSettle();

      expect(c.auth.state, isA<NaoAutenticado>());
      expect(c.me.chamadas, 1);
      expect(c.repo.dispositivosChamadas, 1);
      expect(c.repo.preferenciasChamadas, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('cancelar não sai', (tester) async {
      final c = await abrirConta(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();

      expect(c.auth.sairChamadas, 0);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('botão desabilitado enquanto sai', (tester) async {
      final c = await abrirConta(tester);
      c.auth.segurarAcao = Completer<void>();

      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sair'));
      await tester.pump();

      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sair'))
            .onPressed,
        isNull,
      );
      expect(c.auth.sairChamadas, 1);

      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
    });
  });

  group('durante sair e troca de contexto', () {
    const offline =
        'Sem conexão com a internet. Verifique sua rede e tente novamente.';

    Future<void> iniciarSair(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sair'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    FakeContaRepository repoCompleto() => FakeContaRepository()
      ..aoListarDispositivos = (() async => [
        dispositivo(7),
        dispositivo(9, esteAparelho: true),
      ])
      ..aoListarPreferencias = (() async => preferenciasPadrao());

    Future<void> confirmarRevogar(WidgetTester tester) async {
      await tester.tap(_revogar(0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revogar'));
      await tester.pump();
    }

    testWidgets('falha de um interruptor que chega com sair em andamento: '
        'sem aviso, nada no login', (tester) async {
      final segura = Completer<void>();
      final repo = repoCompleto()..aoDefinir = (_, _) => segura.future;
      final c = await abrirConta(tester, repo: repo);

      await tester.tap(_preferencia(0));
      await tester.pump();
      c.auth.segurarAcao = Completer<void>();
      await iniciarSair(tester);

      segura.completeError(erroApp(AppErrorCode.offline));
      await tester.pump();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);

      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
      c.router.go('/aluno/boletim');
      await tester.pumpAndSettle();

      expect(find.text('tela do boletim'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(offline), findsNothing);
    });

    testWidgets('falha de revogação que chega com sair em andamento: sem '
        'aviso, nada no login', (tester) async {
      final segura = Completer<void>();
      final repo = repoCompleto()..aoRevogar = (_) => segura.future;
      final c = await abrirConta(tester, repo: repo);

      await confirmarRevogar(tester);
      c.auth.segurarAcao = Completer<void>();
      await iniciarSair(tester);

      segura.completeError(erroApp(AppErrorCode.naoAutenticado));
      await tester.pump();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);

      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
      c.router.go('/aluno/boletim');
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      // Não pediu a lista de aparelhos de novo (sem token).
      expect(repo.dispositivosChamadas, 1);
    });

    testWidgets('falha de um interruptor que chega com a troca de contexto '
        'em andamento: sem aviso', (tester) async {
      final segura = Completer<void>();
      final repo = repoCompleto()..aoDefinir = (_, _) => segura.future;
      final c = await abrirConta(
        tester,
        repo: repo,
        me: _meCom([_escolaA, _escolaB]),
      );

      await tester.tap(_preferencia(0));
      await tester.pump();
      c.auth.segurarAcao = Completer<void>();
      await tester.tap(_contexto(1));
      await tester.pump();

      segura.completeError(erroApp(AppErrorCode.offline));
      await tester.pump();
      await tester.pump();

      expect(find.byType(SnackBar), findsNothing);
      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
    });

    void controlesDesabilitados({
      required String nome,
      required Future<void> Function(WidgetTester, ContaAberta) iniciar,
    }) {
      testWidgets('$nome: revogar, interruptores, atualizar e tentar de '
          'novo ficam desabilitados', (tester) async {
        final repo = repoCompleto();
        final c = await abrirConta(
          tester,
          repo: repo,
          me: _meCom([_escolaA, _escolaB]),
        );
        c.auth.segurarAcao = Completer<void>();
        await iniciar(tester, c);

        expect(tester.widget<IconButton>(_revogar(0)).onPressed, isNull);
        for (var i = 0; i < 3; i++) {
          expect(_habilitada(tester, i), isFalse);
        }
        await tester.tap(_revogar(0), warnIfMissed: false);
        await tester.tap(_preferencia(0), warnIfMissed: false);
        await tester.pump();
        expect(repo.revogados, isEmpty);
        expect(repo.definidas, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);

        await tester.fling(find.byType(ListView), const Offset(0, 400), 1500);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(c.me.chamadas, 1);
        expect(repo.dispositivosChamadas, 1);
        expect(repo.preferenciasChamadas, 1);

        c.auth.segurarAcao!.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('$nome: sem "Tentar novamente" no erro de uma seção', (
        tester,
      ) async {
        final repo = FakeContaRepository()
          ..aoListarPreferencias = (() async =>
              throw erroApp(AppErrorCode.offline));
        final c = await abrirConta(
          tester,
          repo: repo,
          me: _meCom([_escolaA, _escolaB]),
        );
        expect(find.text('Tentar novamente'), findsOneWidget);
        c.auth.segurarAcao = Completer<void>();
        await iniciar(tester, c);

        expect(find.text('Tentar novamente'), findsNothing);

        c.auth.segurarAcao!.complete();
        await tester.pumpAndSettle();
      });
    }

    controlesDesabilitados(
      nome: 'sair em andamento',
      iniciar: (tester, c) => iniciarSair(tester),
    );
    controlesDesabilitados(
      nome: 'troca de contexto em andamento',
      iniciar: (tester, c) async {
        await tester.tap(_contexto(1));
        await tester.pump();
      },
    );

    testWidgets('aviso já visível some quando sair começa', (tester) async {
      final repo = repoCompleto()
        ..aoDefinir = (_, _) async => throw erroApp(AppErrorCode.offline);
      final c = await abrirConta(tester, repo: repo);
      await tester.tap(_preferencia(0));
      await tester.pumpAndSettle();
      expect(find.text(offline), findsOneWidget);

      c.auth.segurarAcao = Completer<void>();
      await iniciarSair(tester);
      await tester.pump();

      expect(find.byType(SnackBar), findsNothing);
      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('aviso já visível some quando a troca de contexto começa', (
      tester,
    ) async {
      final repo = repoCompleto()
        ..aoDefinir = (_, _) async => throw erroApp(AppErrorCode.offline);
      final c = await abrirConta(
        tester,
        repo: repo,
        me: _meCom([_escolaA, _escolaB]),
      );
      await tester.tap(_preferencia(0));
      await tester.pumpAndSettle();
      expect(find.text(offline), findsOneWidget);

      c.auth.segurarAcao = Completer<void>();
      await tester.tap(_contexto(1));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(SnackBar), findsNothing);
      c.auth.segurarAcao!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('sair da tela com a sessão encerrada limpa os avisos', (
      tester,
    ) async {
      final repo = repoCompleto()
        ..aoDefinir = (_, _) async => throw erroApp(AppErrorCode.offline);
      final c = await abrirConta(tester, repo: repo);
      await tester.tap(_preferencia(0));
      await tester.pumpAndSettle();
      expect(find.text(offline), findsOneWidget);

      c.auth.definir(const NaoAutenticado(mensagem: 'Sua sessão expirou.'));
      c.router.go('/aluno/boletim');
      await tester.pumpAndSettle();

      expect(find.text('tela do boletim'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('sair() que lança: não vira erro solto, o botão volta e '
        'avisa uma vez', (tester) async {
      final c = await abrirConta(tester);
      c.auth.erroNoSair = StateError('inesperado');

      await iniciarSair(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sair'))
            .onPressed,
        isNotNull,
      );
      expect(
        find.text('Não foi possível concluir a operação. Tente novamente.'),
        findsOneWidget,
      );
    });
  });
}
