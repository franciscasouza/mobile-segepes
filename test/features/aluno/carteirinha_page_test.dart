import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:segepes_app/app.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/format/formatters.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_carteirinha.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/aluno/carteirinha/carteirinha_page.dart';
import 'package:segepes_app/features/aluno/carteirinha/carteirinha_providers.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';

import '../../support/abrir_tela_aluno.dart';
import '../../support/fake_aluno_repository.dart';
import '../../support/fake_auth_controller.dart';

const _url = 'https://exemplo.invalid/carteirinha/validar/TOKEN-EXEMPLO';

/// 1x1 PNG válido.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

Carteirinha _cart([Map<String, dynamic> Function(Map<String, dynamic>)? m]) {
  final json = fixtureJson('carteirinha.json');
  return Carteirinha.fromJson(m == null ? json : m(json));
}

FakeAlunoRepository _com(Carteirinha c, {bool antigo = false, DateTime? em}) =>
    FakeAlunoRepository()
      ..aoBuscarCarteirinha = (_) async => carregado(c, antigo: antigo, em: em);

/// Instante "agora" fixo, antes da validade da fixture (2027-01-01 02:59:59Z).
final _agora = DateTime.utc(2026, 12, 12, 14);

Future<ProviderContainer> _abrir(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  DateTime? agora,
  bool assentar = true,
}) {
  final router = GoRouter(
    initialLocation: '/aluno/carteirinha',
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
        path: '/aluno/carteirinha',
        builder: (_, _) => const CarteirinhaPage(),
      ),
    ],
  );
  addTearDown(router.dispose);
  return abrirTelaAluno(
    tester,
    repo,
    ProviderScope(
      overrides: [agoraProvider.overrideWithValue(() => agora ?? _agora)],
      child: MaterialApp.router(routerConfig: router),
    ),
    assentar: assentar,
  );
}

/// Todo texto desenhado na tela (inclui `RichText`), em um só bloco.
String _tudo(WidgetTester tester) => [
  ...textosDe(tester, find.byType(Scaffold)),
  ...tester
      .widgetList<RichText>(find.byType(RichText))
      .map((r) => r.text.toPlainText()),
].join('\n');

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('só chama a API com a tela aberta', () {
    testWidgets('abrir as abas e a casca não toca carteirinha nem foto', (
      tester,
    ) async {
      final repo = FakeAlunoRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => FakeAuthController(Autenticado(sessaoDeTeste())),
            ),
            alunoRepositoryProvider.overrideWithValue(repo),
          ],
          child: const SegepesApp(),
        ),
      );
      await tester.pumpAndSettle();
      for (final aba in ['Frequência', 'Horário', 'Solicitações', 'Boletim']) {
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(aba),
          ),
        );
        await tester.pumpAndSettle();
      }

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(repo.carteirinhaChamadas, isEmpty);
      expect(repo.fotoChamadas, 0);

      // Só o ícone da carteirinha abre a tela real e chama.
      await tester.tap(find.byTooltip('Carteirinha'));
      await tester.pumpAndSettle();
      expect(find.byType(CarteirinhaPage), findsOneWidget);
      expect(find.text('Aluno Exemplo'), findsOneWidget);
      expect(repo.carteirinhaChamadas, [null]);
      expect(repo.fotoChamadas, 1);
    });

    testWidgets('fechar a tela solta o provider: reabrir pede de novo', (
      tester,
    ) async {
      final repo = FakeAlunoRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => FakeAuthController(Autenticado(sessaoDeTeste())),
            ),
            alunoRepositoryProvider.overrideWithValue(repo),
          ],
          child: const SegepesApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Carteirinha'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CarteirinhaPage), findsNothing);
      await tester.pumpAndSettle();
      expect(repo.carteirinhaChamadas, hasLength(1));

      await tester.tap(find.byTooltip('Carteirinha'));
      await tester.pumpAndSettle();
      expect(repo.carteirinhaChamadas, hasLength(2));
    });
  });

  group('dados', () {
    testWidgets('mostra nome, matrícula, instituição, curso e turma', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());

      expect(find.text('Aluno Exemplo'), findsOneWidget);
      expect(find.text('2026000123'), findsOneWidget);
      expect(find.text('Instituição Exemplo'), findsOneWidget);
      expect(find.text('Curso Técnico Exemplo'), findsOneWidget);
      expect(find.text('Turma Exemplo A'), findsOneWidget);
    });

    testWidgets('curso e turma vazios aparecem como "—"', (tester) async {
      await _abrir(
        tester,
        _com(
          _cart(
            (j) => j
              ..['curso'] = null
              ..['turma'] = '',
          ),
        ),
      );

      expect(find.text('—'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppBar "Carteirinha" com botão de voltar que fecha a tela', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('inicio')),
            routes: [
              GoRoute(
                path: 'aluno/carteirinha',
                builder: (_, _) => const CarteirinhaPage(),
              ),
            ],
          ),
          GoRoute(
            path: '/aluno/boletim',
            builder: (_, _) => const Scaffold(body: Text('boletim')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await abrirTelaAluno(
        tester,
        FakeAlunoRepository(),
        ProviderScope(
          overrides: [agoraProvider.overrideWithValue(() => _agora)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      router.push('/aluno/carteirinha');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Carteirinha'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('inicio'), findsOneWidget);
      expect(find.byType(CarteirinhaPage), findsNothing);
    });

    testWidgets('em link direto (sem tela anterior) voltar vai ao boletim', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('boletim'), findsOneWidget);
    });

    testWidgets('o texto exibido não contém CPF nem a URL do QR', (
      tester,
    ) async {
      final repo = _com(
        _cart(
          (j) => j
            ..['cpf'] = '000.000.000-00'
            ..['documento'] = '00000000000'
            ..['responsavelCpf'] = '000.000.000-00',
        ),
      );
      await _abrir(tester, repo);

      final tudo = _tudo(tester);
      expect(tudo, contains('Aluno Exemplo'));
      // 11 dígitos, com ou sem pontuação.
      expect(
        RegExp(r'\d{3}\.?\d{3}\.?\d{3}-?\d{2}').hasMatch(tudo),
        isFalse,
        reason: tudo,
      );
      expect(tudo, isNot(contains('000.000.000-00')));
      // O token vai só dentro do QR, nunca como texto.
      expect(tudo, isNot(contains('TOKEN-EXEMPLO')));
      expect(tudo, isNot(contains('exemplo.invalid')));
    });
  });

  group('QR', () {
    testWidgets('desenha o QR com a urlValidacao exatamente como veio', (
      tester,
    ) async {
      // Com espaços e caracteres especiais: nada de trim nem reencode.
      const estranha = ' https://exemplo.invalid/c/validar/AbC+/=?x=1&y=ç ';
      await _abrir(tester, _com(_cart((j) => j..['urlValidacao'] = estranha)));

      final qr = tester.widget<QrDeValidacao>(find.byType(QrDeValidacao));
      expect(qr.data, estranha);
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('branco com módulos pretos, centrado e com tamanho legível', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());

      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr.backgroundColor, const Color(0xFFFFFFFF));
      expect(qr.eyeStyle.color, const Color(0xFF000000));
      expect(qr.dataModuleStyle.color, const Color(0xFF000000));
      expect(qr.size, greaterThanOrEqualTo(220));
      // Margem em branco (quiet zone) dentro do próprio QR.
      expect(qr.padding.horizontal, greaterThanOrEqualTo(32));

      final tela = tester.getSize(find.byType(Scaffold).first);
      final centro = tester.getCenter(find.byType(QrImageView));
      expect(centro.dx, closeTo(tela.width / 2, 1));
    });
  });

  group('validade (fuso do aparelho)', () {
    testWidgets('emitidaEm e expiraEm no horário local do aparelho', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());

      // 2026-03-02T09:00:00-03:00 = 12:00 UTC; 2026-12-31T23:59:59-03:00 =
      // 2027-01-01 02:59:59 UTC. Mesmo instante, no fuso de quem olha.
      final emitida = formatarDataHora(DateTime.utc(2026, 3, 2, 12));
      final expira = formatarDataHora(DateTime.utc(2027, 1, 1, 2, 59, 59));
      expect(find.text(emitida), findsOneWidget);
      expect(find.text(expira), findsOneWidget);
      expect(find.text('Emitida em'), findsOneWidget);
      expect(find.text('Válida até'), findsOneWidget);

      // Se o aparelho não está em -03:00, a hora de parede do servidor NÃO
      // pode aparecer.
      if (DateTime.utc(2026, 3, 2, 12).toLocal().hour != 9) {
        expect(find.text('02/03/2026 09:00'), findsNothing);
      }
    });

    testWidgets('mesmo instante com outro offset mostra o mesmo horário', (
      tester,
    ) async {
      await _abrir(
        tester,
        _com(
          _cart(
            (j) => j
              ..['emitidaEm'] = '2026-03-02T12:00:00+00:00'
              ..['expiraEm'] = '2026-12-31T23:59:59-03:00',
          ),
        ),
      );

      expect(
        find.text(formatarDataHora(DateTime.utc(2026, 3, 2, 12))),
        findsOneWidget,
      );
    });

    testWidgets('expiraEm nulo: nenhuma linha de validade nem aviso', (
      tester,
    ) async {
      await _abrir(tester, _com(_cart((j) => j..['expiraEm'] = null)));

      expect(find.text('Válida até'), findsNothing);
      expect(find.text('Carteirinha vencida'), findsNothing);
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('dentro da validade não mostra o aviso de vencida', (
      tester,
    ) async {
      await _abrir(tester, FakeAlunoRepository());
      expect(find.text('Carteirinha vencida'), findsNothing);
    });

    testWidgets(
      'expiraEm no passado: avisa "Carteirinha vencida" e MANTÉM o QR',
      (tester) async {
        await _abrir(
          tester,
          FakeAlunoRepository(),
          agora: DateTime.utc(2027, 1, 1, 3),
        );

        expect(find.text('Carteirinha vencida'), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(
          tester.widget<QrDeValidacao>(find.byType(QrDeValidacao)).data,
          _url,
        );
        expect(find.text('Válida até'), findsOneWidget);
      },
    );

    testWidgets('emitidaEm ausente não quebra: sem a linha "Emitida em"', (
      tester,
    ) async {
      await _abrir(tester, _com(_cart((j) => j..['emitidaEm'] = null)));

      expect(tester.takeException(), isNull);
      expect(find.text('Emitida em'), findsNothing);
      expect(find.byType(QrImageView), findsOneWidget);
    });
  });

  group('foto', () {
    testWidgets('pedida uma vez; sem foto/falha mostra as iniciais', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarFoto = () async => throw const AppException(
          code: AppErrorCode.naoEncontrado,
          message: '',
          statusCode: 404,
        );
      await _abrir(tester, repo);

      expect(find.text('AE'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Aluno Exemplo'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
      expect(tester.takeException(), isNull);

      // Sem laço de repetição.
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(repo.fotoChamadas, 1);
    });

    testWidgets('erro de rede na foto também cai no avatar', (tester) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarFoto = () async =>
            throw const AppException(code: AppErrorCode.offline, message: '');
      await _abrir(tester, repo);

      expect(find.text('AE'), findsOneWidget);
      expect(repo.fotoChamadas, 1);
    });

    testWidgets('erro que não é AppException também não derruba a tela', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarFoto = () async => throw StateError('x');
      await _abrir(tester, repo);

      expect(find.text('AE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('foto válida é desenhada (Image.memory), sem iniciais', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()..aoBuscarFoto = () async => _png;
      await _abrir(tester, repo);

      final imagem = tester.widget<Image>(find.byType(Image));
      expect(imagem.image, isA<MemoryImage>());
      expect(find.text('AE'), findsNothing);
      expect(repo.fotoChamadas, 1);
    });

    testWidgets('bytes corrompidos caem no avatar (errorBuilder)', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarFoto = () async => Uint8List.fromList([1, 2, 3, 4, 5]);
      await _abrir(tester, repo);

      // A decodificação roda fora do relógio falso.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('AE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('resposta vazia vira avatar', (tester) async {
      await _abrir(tester, FakeAlunoRepository());
      expect(find.text('AE'), findsOneWidget);
    });

    testWidgets('foto não é pedida de novo ao atualizar a carteirinha', (
      tester,
    ) async {
      final repo = FakeAlunoRepository();
      final container = await _abrir(tester, repo);
      expect(repo.fotoChamadas, 1);

      container.invalidate(carteirinhaProvider);
      await tester.pumpAndSettle();
      container.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
      await tester.pumpAndSettle();

      expect(repo.carteirinhaChamadas, [null, null, 1100]);
      expect(repo.fotoChamadas, 1);
    });
  });

  group('iniciaisDoNome', () {
    test('primeira letra da primeira e da última palavra, em maiúscula', () {
      expect(iniciaisDoNome('Aluno Exemplo'), 'AE');
      expect(iniciaisDoNome('maria da silva souza'), 'MS');
      expect(iniciaisDoNome('  ana   lima  '), 'AL');
    });

    test('uma palavra dá uma letra; vazio dá "?"', () {
      expect(iniciaisDoNome('Maria'), 'M');
      expect(iniciaisDoNome(''), '?');
      expect(iniciaisDoNome('   '), '?');
    });

    test('não corta caractere fora do plano básico', () {
      expect(iniciaisDoNome('😀 Teste'), '😀T');
    });
  });

  group('erros', () {
    testWidgets('naoEncontrado mostra a mensagem própria', (tester) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) async => throw const AppException(
          code: AppErrorCode.naoEncontrado,
          message: 'Recurso não encontrado.',
          statusCode: 404,
        );
      await _abrir(tester, repo);

      expect(
        find.text('Você não possui matrícula ativa para emitir a carteirinha.'),
        findsOneWidget,
      );
      expect(find.text('Este item não existe mais.'), findsNothing);
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(repo.carteirinhaChamadas, hasLength(1));
    });

    testWidgets('erro transitório: ErrorView e tentar de novo refaz', (
      tester,
    ) async {
      var falhar = true;
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) async {
          if (falhar) {
            throw const AppException(code: AppErrorCode.offline, message: '');
          }
          return carregado(_cart());
        };
      await _abrir(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(repo.carteirinhaChamadas, hasLength(1));

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(repo.carteirinhaChamadas, hasLength(2));
    });

    testWidgets('requisição inválida (400) não oferece repetir', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) async => throw const AppException(
          code: AppErrorCode.requisicaoInvalida,
          message: 'alunoTurmaId inválido.',
          statusCode: 400,
        );
      await _abrir(tester, repo);

      expect(find.text('alunoTurmaId inválido.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('erro silencioso não desenha mensagem', (tester) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) async => throw const AppException(
          code: AppErrorCode.sessaoInvalida,
          message: '',
          statusCode: 401,
        );
      await _abrir(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
    });

    testWidgets('exceção que não é AppException vira erro genérico', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) async => throw StateError('interno');
      await _abrir(tester, repo);

      expect(find.byType(ErrorView), findsOneWidget);
      expect(find.textContaining('interno'), findsNothing);
    });

    testWidgets('enquanto carrega mostra o LoadingView', (tester) async {
      final espera = Completer<Loaded<Carteirinha>>();
      final repo = FakeAlunoRepository()
        ..aoBuscarCarteirinha = (_) => espera.future;
      await _abrir(tester, repo, assentar: false);

      expect(find.byType(LoadingView), findsOneWidget);
      espera.complete(carregado(_cart()));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
    });
  });

  group('dado antigo', () {
    testWidgets('mostra o OfflineBadge com o fetchedAt original e o QR', (
      tester,
    ) async {
      final gravado = DateTime.utc(2026, 12, 10, 8, 5);
      await _abrir(tester, _com(_cart(), antigo: true, em: gravado));

      expect(
        tester.widget<OfflineBadge>(find.byType(OfflineBadge)).fetchedAt,
        gravado,
      );
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('dado novo não mostra o aviso', (tester) async {
      await _abrir(tester, FakeAlunoRepository());
      expect(find.byType(OfflineBadge), findsNothing);
    });
  });

  group('matrícula escolhida', () {
    testWidgets('sem escolha não manda alunoTurmaId', (tester) async {
      final repo = FakeAlunoRepository();
      await _abrir(tester, repo);
      expect(repo.carteirinhaChamadas, [null]);
    });

    testWidgets('com escolha manda o alunoTurmaId e refaz ao trocar', (
      tester,
    ) async {
      final repo = FakeAlunoRepository();
      final container = await _abrir(tester, repo);

      container.read(alunoTurmaSelecionadaProvider.notifier).state = 1100;
      await tester.pumpAndSettle();

      expect(repo.carteirinhaChamadas, [null, 1100]);
    });
  });

  group('tela pequena', () {
    testWidgets('320x568 com texto grande e muito dado: rola, sem overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final repo = _com(
        _cart(
          (j) => j
            ..['nome'] = 'Maria Aparecida dos Santos Oliveira Pereira de Souza'
            ..['nomeInstituicao'] =
                'Instituição Exemplo de Educação Profissional e Tecnológica'
            ..['curso'] = 'Curso Técnico Exemplo em Administração de Empresas'
            ..['turma'] = 'Turma Exemplo A — Noturno 2026/2'
            ..['expiraEm'] = '2026-01-31T23:59:59-03:00',
        ),
        antigo: true,
      );
      await _abrir(tester, repo);

      expect(tester.takeException(), isNull);
      final rolagem = find.byType(SingleChildScrollView);
      expect(rolagem, findsOneWidget);

      // O QR cabe na largura.
      final qr = tester.getRect(find.byType(QrImageView));
      expect(qr.left, greaterThanOrEqualTo(0));
      expect(qr.right, lessThanOrEqualTo(320));

      // Rola até o fim e vê a última linha.
      await tester.scrollUntilVisible(
        find.text('Válida até'),
        100,
        scrollable: find.descendant(
          of: rolagem,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Carteirinha vencida'), findsOneWidget);
    });
  });
}
