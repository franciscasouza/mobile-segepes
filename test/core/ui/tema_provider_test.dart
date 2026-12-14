import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/ui/tema.dart';
import 'package:segepes_app/core/ui/tema_provider.dart';

import '../../support/fake_secure_store.dart';

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    theme: temaClaro(),
    darkTheme: temaEscuro(),
    themeMode: ref.watch(temaProvider),
    home: const Scaffold(body: Column(children: [BotaoTema(), SeletorTema()])),
  );
}

Future<InMemorySecureStore> _abrir(WidgetTester t, {String? salvo}) async {
  final store = InMemorySecureStore();
  if (salvo != null) store.values['preferencia_tema'] = salvo;
  await t.pumpWidget(
    ProviderScope(
      overrides: [secureStoreProvider.overrideWithValue(store)],
      child: const _App(),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

Brightness _brilho(WidgetTester t) =>
    Theme.of(t.element(find.byType(BotaoTema))).brightness;

void main() {
  testWidgets('começa pelo tema do sistema (claro no teste)', (t) async {
    await _abrir(t);
    expect(_brilho(t), Brightness.light);
  });

  testWidgets('o botão alterna para escuro e guarda a escolha', (t) async {
    final store = await _abrir(t);
    await t.tap(find.byKey(const ValueKey('botao-tema')));
    await t.pumpAndSettle();
    expect(_brilho(t), Brightness.dark);
    expect(store.values['preferencia_tema'], 'dark');

    await t.tap(find.byKey(const ValueKey('botao-tema')));
    await t.pumpAndSettle();
    expect(_brilho(t), Brightness.light);
    expect(store.values['preferencia_tema'], 'light');
  });

  testWidgets('a escolha salva é aplicada ao abrir', (t) async {
    await _abrir(t, salvo: 'dark');
    expect(_brilho(t), Brightness.dark);
  });

  testWidgets('o seletor escolhe Sistema, Claro ou Escuro', (t) async {
    final store = await _abrir(t);
    await t.tap(find.text('Escuro'));
    await t.pumpAndSettle();
    expect(_brilho(t), Brightness.dark);
    await t.tap(find.text('Sistema'));
    await t.pumpAndSettle();
    expect(_brilho(t), Brightness.light);
    expect(store.values['preferencia_tema'], 'system');
  });
}
