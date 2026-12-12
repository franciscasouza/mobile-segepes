import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/data/models/aluno_turma.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/notificacoes/notificacoes_providers.dart';
import 'package:segepes_app/features/shell/aluno_shell.dart';

import '../../support/fake_aluno_repository.dart';

Widget _app({
  int naoLidas = 0,
  int indice = 0,
  void Function(int)? aoSelecionar,
  List<TurmaAluno>? turmas,
}) => ProviderScope(
  overrides: [
    notificacoesNaoLidasProvider.overrideWithValue(naoLidas),
    // O seletor de matrícula (no AppBar) lê as turmas; sem rede nos testes.
    turmasProvider.overrideWith(
      (ref) async => carregado(turmas ?? [turmaDeTeste(1201)]),
    ),
  ],
  child: MaterialApp(
    home: AlunoShell(
      indiceAtual: indice,
      aoSelecionar: aoSelecionar ?? (_) {},
      child: const Text('corpo'),
    ),
  ),
);

void main() {
  testWidgets('renderiza 4 destinos e o corpo', (tester) async {
    await tester.pumpWidget(_app());

    final barra = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(barra.destinations, hasLength(4));
    for (final r in ['Boletim', 'Frequência', 'Horário', 'Solicitações']) {
      expect(
        find.descendant(of: find.byType(NavigationBar), matching: find.text(r)),
        findsOneWidget,
        reason: r,
      );
    }
    expect(find.text('corpo'), findsOneWidget);
  });

  testWidgets('título do AppBar acompanha o destino atual', (tester) async {
    await tester.pumpWidget(_app(indice: 2));
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Horário')),
      findsOneWidget,
    );
  });

  testWidgets('tocar num destino chama aoSelecionar com o índice', (
    tester,
  ) async {
    int? escolhido;
    await tester.pumpWidget(_app(aoSelecionar: (i) => escolhido = i));
    await tester.tap(find.text('Solicitações'));
    expect(escolhido, 3);
  });

  testWidgets('AppBar tem carteirinha, notificações e conta', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.byTooltip('Carteirinha'), findsOneWidget);
    expect(find.byTooltip('Notificações'), findsOneWidget);
    expect(find.byTooltip('Conta'), findsOneWidget);
  });

  testWidgets('sino sem selo quando não há não lidas', (tester) async {
    await tester.pumpWidget(_app());
    final selo = tester.widget<Badge>(find.byType(Badge));
    expect(selo.isLabelVisible, isFalse);
  });

  testWidgets('sino mostra a contagem quando > 0', (tester) async {
    await tester.pumpWidget(_app(naoLidas: 3));
    final selo = tester.widget<Badge>(find.byType(Badge));
    expect(selo.isLabelVisible, isTrue);
    expect(find.text('3'), findsOneWidget);
  });

  group('seletor de matrícula', () {
    testWidgets('não aparece com uma só matrícula', (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Trocar matrícula'), findsNothing);
    });

    testWidgets('não aparece sem matrícula', (tester) async {
      await tester.pumpWidget(_app(turmas: const []));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Trocar matrícula'), findsNothing);
    });

    testWidgets('aparece, antes das demais ações, com mais de uma', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(turmas: [turmaDeTeste(1201), turmaDeTeste(1100, ativa: false)]),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Trocar matrícula'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byTooltip('Trocar matrícula')).dx,
        lessThan(tester.getTopLeft(find.byTooltip('Carteirinha')).dx),
      );
    });
  });
}
