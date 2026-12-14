import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/tema_provider.dart';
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
    final naoLidas = _naoLidasVisiveis(ref.watch(notificacoesNaoLidasProvider));
    return Scaffold(
      appBar: AppBar(
        title: Text(_destinos[indiceAtual].rotulo),
        actions: [
          // Troca de matrícula: só aparece com mais de uma (as telas do aluno
          // compartilham a escolha).
          const MatriculaSelector(),
          const BotaoTema(),
          IconButton(
            tooltip: 'Carteirinha',
            icon: const Icon(Icons.badge_outlined),
            onPressed: () => context.push('/aluno/carteirinha'),
          ),
          IconButton(
            tooltip: 'Notificações',
            icon: _SeloNotificacoes(naoLidas),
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

/// Quantidade a mostrar no selo, ou `null` para não mostrar nada: enquanto a
/// contagem carrega (inclusive depois de uma troca de sessão, para nunca
/// exibir o número de outro usuário), com erro, ou sem não lidas. Atualizar a
/// contagem (depois de ler uma notificação) mantém o número anterior até o
/// novo chegar.
int? _naoLidasVisiveis(AsyncValue<int> contagem) {
  if (contagem.hasError) return null;
  if (contagem.isLoading && !contagem.isRefreshing) return null;
  final n = contagem.value;
  return n == null || n <= 0 ? null : n;
}

/// Sino com o selo de não lidas (texto limitado a "99+") e rótulo acessível.
class _SeloNotificacoes extends StatelessWidget {
  const _SeloNotificacoes(this.naoLidas);

  final int? naoLidas;

  @override
  Widget build(BuildContext context) {
    final n = naoLidas;
    const icone = Icon(Icons.notifications_outlined);
    if (n == null) return const Badge(isLabelVisible: false, child: icone);
    return Semantics(
      label: n == 1 ? '1 notificação não lida' : '$n notificações não lidas',
      excludeSemantics: true,
      child: Badge(label: Text(n > 99 ? '99+' : '$n'), child: icone),
    );
  }
}
