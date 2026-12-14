import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/tema_provider.dart';

const _destinos = <({String rotulo, IconData icone, IconData selecionado})>[
  (rotulo: 'Hoje', icone: Icons.today_outlined, selecionado: Icons.today),
  (
    rotulo: 'Turmas',
    icone: Icons.menu_book_outlined,
    selecionado: Icons.menu_book,
  ),
];

/// Casca do professor: `AppBar` (tema, notificações, conta) e as abas.
class ProfessorShell extends ConsumerWidget {
  const ProfessorShell({
    super.key,
    required this.indiceAtual,
    required this.aoSelecionar,
    required this.child,
  });

  final int indiceAtual;
  final ValueChanged<int> aoSelecionar;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_destinos[indiceAtual].rotulo),
        actions: [
          const BotaoTema(),
          IconButton(
            tooltip: 'Notificações',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => context.push('/notificacoes'),
          ),
          IconButton(
            tooltip: 'Conta',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => context.push('/conta'),
          ),
        ],
      ),
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: indiceAtual,
        onDestinationSelected: aoSelecionar,
        destinations: [
          for (final d in _destinos)
            NavigationDestination(
              icon: Icon(d.icone),
              selectedIcon: Icon(d.selecionado),
              label: d.rotulo,
            ),
        ],
      ),
    );
  }
}
