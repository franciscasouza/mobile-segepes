import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/ui/splash_view.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/push/push_service.dart';

import 'support/fake_aluno_repository.dart';
import 'support/fake_auth_controller.dart';
import 'support/fake_professor_repository.dart';
import 'support/fake_push_service.dart';
import 'support/notificacoes_harness.dart';

Future<FakeAuthController> _subir(
  WidgetTester tester,
  AuthState estado, {
  Object? restaurarErro,
  List<Override> extras = const [],
}) async {
  final fake = FakeAuthController(estado)..restaurarErro = restaurarErro;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => fake),
        // O boletim é a primeira tela do aluno: repositório falso, sem rede.
        alunoRepositoryProvider.overrideWithValue(FakeAlunoRepository()),
        ...extras,
      ],
      child: const SegepesApp(),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('dispara restaurar uma vez, sem bloquear o primeiro frame', (
    tester,
  ) async {
    final fake = await _subir(tester, const NaoAutenticado());
    expect(fake.restaurarChamadas, 1);
    expect(find.byType(MaterialApp), findsOneWidget);
  });

  testWidgets('idioma pt-BR', (tester) async {
    await _subir(tester, const NaoAutenticado());
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.locale, const Locale('pt', 'BR'));
  });

  testWidgets('aluno autenticado cai no boletim dentro da casca', (
    tester,
  ) async {
    await _subir(tester, Autenticado(sessaoDeTeste()));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Nota total'), findsOneWidget);
  });

  testWidgets('professor cai na casca dele (Hoje e Turmas)', (tester) async {
    await _subir(
      tester,
      Autenticado(sessaoDeTeste(perfil: PerfilApp.professor)),
      extras: [
        professorRepositoryProvider.overrideWithValue(
          FakeProfessorRepository(),
        ),
      ],
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Hoje'), findsWidgets);
    expect(find.text('Turmas'), findsOneWidget);
    expect(find.text('Boletim'), findsNothing);
  });

  testWidgets('segue as mudanças do AuthState', (tester) async {
    final fake = await _subir(tester, const NaoAutenticado());
    expect(find.byType(NavigationBar), findsNothing);

    fake.definir(Autenticado(sessaoDeTeste()));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);

    fake.definir(const NaoAutenticado());
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('senha pendente só alcança a troca de senha', (tester) async {
    await _subir(
      tester,
      PrecisaTrocarSenha(sessaoDeTeste(deveTrocarSenha: true)),
    );
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Trocar senha'), findsWidgets);
  });

  testWidgets('/carregando mostra a splash', (tester) async {
    final fake = FakeAuthController(const AuthCarregando());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith(() => fake)],
        child: const SegepesApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SplashView), findsOneWidget);
  });

  testWidgets('restaurar que lança não deixa o app preso no spinner', (
    tester,
  ) async {
    await _subir(
      tester,
      const AuthCarregando(),
      restaurarErro: StateError('falha inesperada'),
    );
    expect(find.byType(SplashView), findsNothing);
    expect(find.text('Entrar'), findsWidgets);
  });

  group('push', () {
    testWidgets('o app liga o push à sessão: envia o token ao autenticar', (
      tester,
    ) async {
      final push = FakePushService();
      final repoComToken = _RepoQueRegistra();
      await _subir(
        tester,
        Autenticado(sessaoDeTeste()),
        extras: [
          pushServiceProvider.overrideWithValue(push),
          notificacoesRepositoryProvider.overrideWithValue(repoComToken),
        ],
      );
      expect(push.iniciarChamadas, 1);
      expect(repoComToken.tokens, ['token-1']);
    });

    testWidgets('tocar no push abre as notificações', (tester) async {
      final push = FakePushService();
      final repo = FakeNotificacoesRepository();
      await _subir(
        tester,
        Autenticado(sessaoDeTeste()),
        extras: [
          pushServiceProvider.overrideWithValue(push),
          notificacoesRepositoryProvider.overrideWithValue(repo),
        ],
      );
      expect(find.text('Notificações'), findsNothing);

      push.tocar(const PushRecebido(tipo: '1'));
      await tester.pumpAndSettle();
      expect(repo.listarChamadas, isNotEmpty);
      expect(find.text('Notificações'), findsWidgets);
    });
  });
}

/// Repositório de notificações que registra o token enviado.
class _RepoQueRegistra extends FakeNotificacoesRepository {
  final List<String?> tokens = [];

  @override
  Future<void> definirPushToken(String? token) async => tokens.add(token);
}
