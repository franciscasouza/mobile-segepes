import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/shell/professor_provisorio_page.dart';

import '../../support/fake_auth_controller.dart';

Future<FakeAuthController> _abrir(
  WidgetTester tester,
  SessaoApp sessao, {
  void Function(FakeAuthController)? configurar,
}) async {
  final fake = FakeAuthController(Autenticado(sessao));
  configurar?.call(fake);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authControllerProvider.overrideWith(() => fake)],
      child: const MaterialApp(home: ProfessorProvisorioPage()),
    ),
  );
  return fake;
}

void main() {
  const outro = ContextoApp(
    instituicaoId: 2,
    nomeInstituicao: 'Escola Dois',
    perfil: PerfilApp.aluno,
  );

  testWidgets('mostra o aviso e o botão Sair, sem Trocar contexto', (
    tester,
  ) async {
    final fake = await _abrir(
      tester,
      sessaoDeTeste(perfil: PerfilApp.professor),
    );

    expect(
      find.text('A área do professor chega em uma próxima versão.'),
      findsOneWidget,
    );
    expect(find.text('Trocar contexto'), findsNothing);

    await tester.tap(find.text('Sair'));
    await tester.pump();
    expect(fake.sairChamadas, 1);
  });

  testWidgets('com outro contexto, oferece a troca e a executa', (
    tester,
  ) async {
    final fake = await _abrir(
      tester,
      sessaoDeTeste(perfil: PerfilApp.professor, outros: [outro]),
    );

    await tester.tap(find.text('Trocar contexto'));
    await tester.pumpAndSettle();
    expect(find.text('Escola Dois — Aluno'), findsOneWidget);

    await tester.tap(find.text('Escola Dois — Aluno'));
    await tester.pumpAndSettle();
    expect(fake.contextosTrocados, [outro]);
  });

  Future<void> trocarParaOutro(WidgetTester tester) async {
    await tester.tap(find.text('Trocar contexto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escola Dois — Aluno'));
    await tester.pumpAndSettle();
  }

  testWidgets('caminho fechado: estado já tem a mensagem, sem snackbar', (
    tester,
  ) async {
    const mensagem = 'Não foi possível trocar de contexto. Entre novamente.';
    final fake = await _abrir(
      tester,
      sessaoDeTeste(perfil: PerfilApp.professor, outros: [outro]),
      configurar: (f) {
        f.erroNaTroca = const AppException(
          code: AppErrorCode.erroInterno,
          message: mensagem,
        );
        f.estadoNaFalhaDaTroca = const NaoAutenticado(mensagem: mensagem);
      },
    );

    await trocarParaOutro(tester);

    expect(fake.contextosTrocados, [outro]);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.text('Algo deu errado do nosso lado. Tente novamente.'),
      findsNothing,
    );
  });

  testWidgets('falha com o estado ainda Autenticado mostra o snackbar', (
    tester,
  ) async {
    await _abrir(
      tester,
      sessaoDeTeste(perfil: PerfilApp.professor, outros: [outro]),
      configurar: (f) => f.erroNaTroca = const AppException(
        code: AppErrorCode.perfilNaoDisponivel,
        message: 'Perfil indisponível neste momento.',
      ),
    );

    await trocarParaOutro(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Perfil indisponível neste momento.'), findsOneWidget);
  });

  testWidgets('erro silencioso (cancelado) não mostra snackbar', (
    tester,
  ) async {
    await _abrir(
      tester,
      sessaoDeTeste(perfil: PerfilApp.professor, outros: [outro]),
      configurar: (f) => f.erroNaTroca = const AppException(
        code: AppErrorCode.cancelado,
        message: 'x',
      ),
    );

    await trocarParaOutro(tester);

    expect(find.byType(SnackBar), findsNothing);
  });
}
