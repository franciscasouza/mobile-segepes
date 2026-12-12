import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/format/formatters.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../data/models/solicitacao.dart';
import 'solicitacoes_providers.dart';

/// Erro de carregamento como [AppException]; o repositório só lança essa, e
/// qualquer outra coisa vira erro genérico (sem expor o texto original).
AppException comoAppException(Object erro) => erro is AppException
    ? erro
    : const AppException(code: AppErrorCode.desconhecido, message: '');

/// Casca das telas de solicitações (dados SEM cache): carregando, erro e
/// dado. Durante uma recarga o dado anterior continua na tela (o estado dos
/// formulários e do download não se perde); erros silenciosos (sessão
/// inválida) não desenham nada, porque o roteador leva ao login.
class VistaAssincrona<T> extends StatelessWidget {
  const VistaAssincrona({
    super.key,
    required this.valor,
    required this.aoTentarDeNovo,
    required this.construir,
  });

  final AsyncValue<T> valor;
  final VoidCallback aoTentarDeNovo;
  final Widget Function(T dado) construir;

  @override
  Widget build(BuildContext context) {
    if (valor.isLoading && !valor.hasValue) return const LoadingView();
    return valor.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => const LoadingView(),
      error: (erro, _) =>
          ErrorView(comoAppException(erro), aoTentarDeNovo: aoTentarDeNovo),
      data: construir,
    );
  }
}

/// Lista de solicitações do aluno. É uma ABA: só o corpo, sem `Scaffold` nem
/// `AppBar` (a `AlunoShell` é dona deles).
class SolicitacoesPage extends ConsumerWidget {
  const SolicitacoesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void recarregar() => ref.invalidate(solicitacoesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: FilledButton.icon(
            onPressed: () => context.push(rotaNovaSolicitacao),
            icon: const Icon(Icons.add),
            label: const Text('Nova solicitação'),
          ),
        ),
        Expanded(
          child: VistaAssincrona(
            valor: ref.watch(solicitacoesProvider),
            aoTentarDeNovo: recarregar,
            construir: (lista) => RefreshIndicator(
              onRefresh: () async {
                recarregar();
                try {
                  await ref.read(solicitacoesProvider.future);
                } on Object {
                  // O erro aparece na própria tela.
                }
              },
              child: _Lista(lista),
            ),
          ),
        ),
      ],
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista(this.itens);

  final List<SolicitacaoResumo> itens;

  @override
  Widget build(BuildContext context) {
    if (itens.isEmpty) {
      return ListView(
        // Permite puxar para atualizar mesmo sem nada para mostrar.
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Você ainda não fez solicitações.')),
          ),
        ],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: itens.length,
      // Chave pela posição: o servidor nunca deveria repetir o id, mas a
      // tela não depende disso.
      itemBuilder: (context, i) =>
          _Linha(key: ValueKey('solicitacao-linha-$i'), item: itens[i]),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha({super.key, required this.item});

  final SolicitacaoResumo item;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Column(
      children: [
        ListTile(
          title: Text(rotuloTipoSolicitacao(item.tipo)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Protocolo ${item.protocolo}'),
              Text('Criada em ${formatarDataHora(item.criadaEm)}'),
            ],
          ),
          trailing: Text(
            rotuloStatus(item.status),
            style: tema.textTheme.labelLarge,
          ),
          onTap: () => context.push(rotaDaSolicitacao(item.id)),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
