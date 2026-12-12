import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/features/aluno/matricula_selector.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';

import 'fake_aluno_repository.dart';
import 'fake_auth_controller.dart';

/// Aba do aluno como a casca a desenha: só o corpo, dentro de um `Scaffold`
/// com o seletor de matrícula no `AppBar`.
Widget cascaDeAba(Widget corpo) => MaterialApp(
  home: Scaffold(
    appBar: AppBar(actions: const [MatriculaSelector()]),
    body: corpo,
  ),
);

/// Monta [app] com o repositório falso e um aluno autenticado. Devolve o
/// container para o teste mexer nos providers.
Future<ProviderContainer> abrirTelaAluno(
  WidgetTester tester,
  FakeAlunoRepository repo,
  Widget app, {
  FakeAuthController? auth,
  bool assentar = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      alunoRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(
        () => auth ?? FakeAuthController(Autenticado(sessaoDeTeste())),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: app),
  );
  if (assentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return container;
}

/// Todos os textos exibidos dentro de [dentro].
Iterable<String> textosDe(WidgetTester tester, Finder dentro) => tester
    .widgetList<Text>(find.descendant(of: dentro, matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');

/// `0` isolado (não `40`, `10,0` etc.), com ou sem casas decimais.
final zeroIsolado = RegExp(r'(^|[^\d,.])0([.,]0+)?($|[^\d,.])');
