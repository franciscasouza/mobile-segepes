import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/auth/trocar_senha_page.dart';

import '../../support/fake_auth_controller.dart';

Future<FakeAuthController> _abrir(
  WidgetTester tester, {
  void Function(FakeAuthController)? configurar,
}) async {
  final fake = FakeAuthController(
    PrecisaTrocarSenha(sessaoDeTeste(deveTrocarSenha: true)),
  );
  configurar?.call(fake);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authControllerProvider.overrideWith(() => fake)],
      child: const MaterialApp(home: TrocarSenhaPage()),
    ),
  );
  return fake;
}

Finder get _atual => find.byKey(const ValueKey('campo-senha-atual'));
Finder get _nova => find.byKey(const ValueKey('campo-nova-senha'));
Finder get _confirmar => find.byKey(const ValueKey('campo-confirmar-senha'));
Finder get _botao => find.byKey(const ValueKey('botao-trocar-senha'));

Future<void> _preencher(
  WidgetTester tester, {
  String atual = 'senha-de-teste',
  String nova = 'nova-senha-de-teste',
  String confirmar = 'nova-senha-de-teste',
}) async {
  await tester.enterText(_atual, atual);
  await tester.enterText(_nova, nova);
  await tester.enterText(_confirmar, confirmar);
}

Future<void> _enviar(WidgetTester tester) async {
  await tester.ensureVisible(_botao);
  await tester.tap(_botao);
  await tester.pump();
}

void main() {
  testWidgets('tem três campos de senha ocultos', (tester) async {
    await _abrir(tester);
    for (final campo in [_atual, _nova, _confirmar]) {
      final tf = tester.widget<TextField>(
        find.descendant(of: campo, matching: find.byType(TextField)),
      );
      expect(tf.obscureText, isTrue);
    }
  });

  testWidgets('confirmar diferente de nova bloqueia no cliente', (
    tester,
  ) async {
    final fake = await _abrir(tester);
    await _preencher(tester, confirmar: 'outra-coisa');
    await _enviar(tester);
    expect(find.text('As senhas não conferem.'), findsOneWidget);
    expect(fake.trocarSenhaChamadas, isEmpty);
  });

  testWidgets('campos vazios bloqueiam o envio', (tester) async {
    final fake = await _abrir(tester);
    await _enviar(tester);
    expect(find.text('Informe a senha atual.'), findsOneWidget);
    expect(find.text('Informe a nova senha.'), findsOneWidget);
    expect(find.text('Confirme a nova senha.'), findsOneWidget);
    expect(fake.trocarSenhaChamadas, isEmpty);
  });

  testWidgets('sucesso chama o controlador e não navega', (tester) async {
    final fake = await _abrir(tester);
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(fake.trocarSenhaChamadas, hasLength(1));
    final c = fake.trocarSenhaChamadas.single;
    expect(c.atual, 'senha-de-teste');
    expect(c.nova, 'nova-senha-de-teste');
    expect(c.confirmar, 'nova-senha-de-teste');
    // Continua na mesma página: quem navega é o redirecionamento do router.
    expect(find.byType(TrocarSenhaPage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('durante a chamada o botão fica desabilitado', (tester) async {
    final segurar = Completer<void>();
    final fake = await _abrir(tester, configurar: (f) => f.segurar = segurar);
    await _preencher(tester);
    await _enviar(tester);
    expect(tester.widget<FilledButton>(_botao).onPressed, isNull);
    await tester.tap(_botao, warnIfMissed: false);
    await tester.pump();
    expect(fake.trocarSenhaChamadas, hasLength(1));
    segurar.complete();
    await tester.pump();
    expect(tester.widget<FilledButton>(_botao).onPressed, isNotNull);
  });

  testWidgets('a message de requisicaoInvalida do servidor aparece', (
    tester,
  ) async {
    const msg = 'A nova senha deve ter pelo menos 8 caracteres.';
    await _abrir(
      tester,
      configurar: (f) => f.erroNaTrocaDeSenha = const AppException(
        code: AppErrorCode.requisicaoInvalida,
        message: msg,
        statusCode: 400,
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(find.text(msg), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('erro silencioso não mostra nada', (tester) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNaTrocaDeSenha = const AppException(
        code: AppErrorCode.sessaoInvalida,
        message: 'texto-interno',
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(find.text('texto-interno'), findsNothing);
    expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
  });

  testWidgets('offline mostra o texto de conexão', (tester) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNaTrocaDeSenha = const AppException(
        code: AppErrorCode.offline,
        message: 'x',
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(
      find.text(
        'Sem conexão com a internet. Verifique sua rede e tente novamente.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('botão Sair chama sair()', (tester) async {
    final fake = await _abrir(tester);
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Sair'));
    await tester.tap(find.widgetWithText(TextButton, 'Sair'));
    await tester.pump();
    expect(fake.sairChamadas, 1);
  });
}
