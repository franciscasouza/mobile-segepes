import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../aluno/matricula_selector.dart';
import '../notificacoes/notificacoes_providers.dart';

const _destinos = <({String rotulo, IconData icone, IconData selecionado})>[
  (
    rotulo: 'Boletim',
    icone: Icons.grading_outlined,
    selecionado: Icons.grading,
  ),
  (
    rotulo: 'Frequência',
    icone: Icons.fact_check_outlined,
    selecionado: Icons.fact_check,
  ),
  (
    rotulo: 'Horário',
    icone: Icons.schedule_outlined,
    selecionado: Icons.schedule,
  ),
  (
    rotulo: 'Solicitações',
    icone: Icons.description_outlined,
    selecionado: Icons.description,
  ),
];

/// Casca do aluno: `AppBar` (carteirinha, sino, conta) e barra de 4 abas.
/// Não conhece o roteador além das ações do `AppBar`: o índice e a troca de
/// aba chegam por parâmetro.
class AlunoShell extends ConsumerWidget {
  const AlunoShell({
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
    final naoLidas = ref.watch(notificacoesNaoLidasProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_destinos[indiceAtual].rotulo),
        actions: [
          // Troca de matrícula: só aparece com mais de uma (as telas do aluno
          // compartilham a escolha).
          const MatriculaSelector(),
          IconButton(
            tooltip: 'Carteirinha',
            icon: const Icon(Icons.badge_outlined),
            onPressed: () => context.push('/aluno/carteirinha'),
          ),
          IconButton(
            tooltip: 'Notificações',
            icon: Badge(
              isLabelVisible: naoLidas > 0,
              label: Text('$naoLidas'),
              child: const Icon(Icons.notifications_outlined),
            ),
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
