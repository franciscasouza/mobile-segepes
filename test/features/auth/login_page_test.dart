import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/auth/login_page.dart';

import '../../support/fake_auth_controller.dart';

const _cpf = '52998224725';
const _cpfMascarado = '529.982.247-25';
const _senha = 'senha-de-teste';

Future<FakeAuthController> _abrir(
  WidgetTester tester, {
  AuthState inicial = const NaoAutenticado(),
  void Function(FakeAuthController)? configurar,
}) async {
  final fake = FakeAuthController(inicial);
  configurar?.call(fake);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authControllerProvider.overrideWith(() => fake)],
      child: const MaterialApp(home: LoginPage()),
    ),
  );
  return fake;
}

Finder get _campoCpf => find.byKey(const ValueKey('campo-cpf'));
Finder get _campoSenha => find.byKey(const ValueKey('campo-senha'));
Finder get _botaoEntrar => find.byKey(const ValueKey('botao-entrar'));

String _textoDe(WidgetTester tester, Finder campo) => tester
    .widget<TextField>(
      find.descendant(of: campo, matching: find.byType(TextField)),
    )
    .controller!
    .text;

Future<void> _preencher(
  WidgetTester tester, {
  String cpf = _cpf,
  String senha = _senha,
}) async {
  await tester.enterText(_campoCpf, cpf);
  await tester.enterText(_campoSenha, senha);
}

Future<void> _enviar(WidgetTester tester) async {
  await tester.ensureVisible(_botaoEntrar);
  await tester.tap(_botaoEntrar);
  await tester.pump();
}

void main() {
  testWidgets('aplica a máscara 000.000.000-00 e limita a 11 dígitos', (
    tester,
  ) async {
    await _abrir(tester);
    await tester.enterText(_campoCpf, '529982247259999');
    expect(_textoDe(tester, _campoCpf), '529.982.247-25');
    await tester.enterText(_campoCpf, '5299');
    expect(_textoDe(tester, _campoCpf), '529.9');
  });

  testWidgets('envia ao controlador só os 11 dígitos', (tester) async {
    final fake = await _abrir(tester);
    await _preencher(tester, cpf: _cpfMascarado);
    expect(_textoDe(tester, _campoCpf), _cpfMascarado);
    await _enviar(tester);
    expect(fake.entrarChamadas, hasLength(1));
    expect(fake.entrarChamadas.single.cpf, _cpf);
    expect(fake.entrarChamadas.single.senha, _senha);
  });

  testWidgets('CPF incompleto mostra aviso e não chama o controlador', (
    tester,
  ) async {
    final fake = await _abrir(tester);
    await _preencher(tester, cpf: '5299822');
    await _enviar(tester);
    expect(find.text('Informe o CPF completo.'), findsOneWidget);
    expect(fake.entrarChamadas, isEmpty);
  });

  testWidgets('senha vazia bloqueia o envio', (tester) async {
    final fake = await _abrir(tester);
    await _preencher(tester, senha: '');
    await _enviar(tester);
    expect(find.text('Informe a senha.'), findsOneWidget);
    expect(fake.entrarChamadas, isEmpty);
  });

  testWidgets('durante a chamada o botão fica desabilitado', (tester) async {
    final segurar = Completer<void>();
    final fake = await _abrir(tester, configurar: (f) => f.segurar = segurar);
    await _preencher(tester);
    await _enviar(tester);
    expect(
      tester.widget<FilledButton>(_botaoEntrar).onPressed,
      isNull,
      reason: 'sem duplo toque',
    );
    await tester.tap(_botaoEntrar, warnIfMissed: false);
    await tester.pump();
    expect(fake.entrarChamadas, hasLength(1));

    segurar.complete();
    await tester.pump();
    expect(tester.widget<FilledButton>(_botaoEntrar).onPressed, isNotNull);
  });

  testWidgets(
    'credenciaisInvalidas: mostra a mensagem UMA vez, mantém o CPF e limpa a senha',
    (tester) async {
      const msg = 'CPF ou senha incorretos.';
      await _abrir(
        tester,
        configurar: (f) {
          f.erroNoLogin = const AppException(
            code: AppErrorCode.credenciaisInvalidas,
            message: msg,
          );
          f.estadoNaFalhaDoLogin = const NaoAutenticado(mensagem: msg);
        },
      );
      await _preencher(tester);
      await _enviar(tester);
      await tester.pump();

      expect(find.text(msg), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(_textoDe(tester, _campoCpf), _cpfMascarado);
      expect(_textoDe(tester, _campoSenha), isEmpty);
    },
  );

  testWidgets('perfilNaoDisponivel (estado + exceção) aparece uma vez', (
    tester,
  ) async {
    const msg = 'Este perfil não está disponível no aplicativo.';
    await _abrir(
      tester,
      configurar: (f) {
        f.erroNoLogin = const AppException(
          code: AppErrorCode.perfilNaoDisponivel,
          message: msg,
        );
        f.estadoNaFalhaDoLogin = const NaoAutenticado(mensagem: msg);
      },
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(find.text(msg), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('offline mostra "Sem conexão. Verifique sua internet."', (
    tester,
  ) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNoLogin = const AppException(
        code: AppErrorCode.offline,
        message: 'Sem conexão. Verifique sua internet e tente novamente.',
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(find.text('Sem conexão. Verifique sua internet.'), findsOneWidget);
    expect(_textoDe(tester, _campoCpf), _cpfMascarado);
  });

  testWidgets('manutenção mostra a message do servidor', (tester) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNoLogin = const AppException(
        code: AppErrorCode.manutencao,
        message: 'Voltamos às 18h.',
        statusCode: 503,
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(find.text('Voltamos às 18h.'), findsOneWidget);
  });

  testWidgets('manutenção com message vazia usa o texto padrão', (
    tester,
  ) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNoLogin = const AppException(
        code: AppErrorCode.manutencao,
        message: '',
        statusCode: 503,
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(
      find.text('Sistema em manutenção. Tente novamente mais tarde.'),
      findsOneWidget,
    );
  });

  testWidgets('erro silencioso (cancelado/sessaoInvalida) não mostra nada', (
    tester,
  ) async {
    for (final code in [AppErrorCode.cancelado, AppErrorCode.sessaoInvalida]) {
      await _abrir(
        tester,
        configurar: (f) =>
            f.erroNoLogin = AppException(code: code, message: 'texto-interno'),
      );
      await _preencher(tester);
      await _enviar(tester);
      await tester.pump();
      expect(find.text('texto-interno'), findsNothing);
      expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    }
  });

  testWidgets('outro erro (interno) mostra o texto genérico', (tester) async {
    await _abrir(
      tester,
      configurar: (f) => f.erroNoLogin = const AppException(
        code: AppErrorCode.erroInterno,
        message: 'x',
        statusCode: 500,
      ),
    );
    await _preencher(tester);
    await _enviar(tester);
    await tester.pump();
    expect(
      find.text('Algo deu errado do nosso lado. Tente novamente.'),
      findsOneWidget,
    );
  });

  testWidgets('senha usa obscureText e a visibilidade alterna', (tester) async {
    await _abrir(tester);
    TextField campo() => tester.widget<TextField>(
      find.descendant(of: _campoSenha, matching: find.byType(TextField)),
    );
    expect(campo().obscureText, isTrue);
    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pump();
    expect(campo().obscureText, isFalse);
    await tester.tap(find.byTooltip('Ocultar senha'));
    await tester.pump();
    expect(campo().obscureText, isTrue);
  });

  testWidgets(
    'mensagem inicial de NaoAutenticado aparece acima do formulário',
    (tester) async {
      await _abrir(
        tester,
        inicial: const NaoAutenticado(mensagem: mensagemSessaoExpirada),
      );
      expect(find.text(mensagemSessaoExpirada), findsOneWidget);
      final topoAviso = tester.getTopLeft(find.text(mensagemSessaoExpirada)).dy;
      expect(topoAviso, lessThan(tester.getTopLeft(_campoCpf).dy));
    },
  );

  testWidgets('sem mensagem, nenhum aviso aparece', (tester) async {
    await _abrir(tester);
    expect(find.byKey(const ValueKey('aviso-login')), findsNothing);
  });
}
