import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../core/ui/error_view.dart';
import '../../core/ui/loading_view.dart';
import '../../data/models/notificacao.dart';
import '../aluno/solicitacoes/solicitacoes_page.dart' show comoAppException;
import 'notificacoes_providers.dart';

const _rotuloMarcarTodas = 'Marcar todas como lidas';

/// Mostra [erro] uma vez, num aviso que não bloqueia nada. Erros silenciosos
/// (sessão inválida, cancelado) não viram aviso: o roteador cuida deles.
void _avisar(ScaffoldMessengerState messenger, Object erro) {
  final e = comoAppException(erro);
  if (e.erroSilencioso) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(mensagemDeErro(e))));
}

/// Notificações do aluno. Tela cheia, FORA da casca das abas: tem o próprio
/// `Scaffold` e `AppBar`, com botão de voltar.
class NotificacoesPage extends ConsumerStatefulWidget {
  const NotificacoesPage({super.key});

  @override
  ConsumerState<NotificacoesPage> createState() => _NotificacoesPageState();
}

class _NotificacoesPageState extends ConsumerState<NotificacoesPage> {
  @override
  void initState() {
    super.initState();
    // O selo da casca nunca fica num número que esta tela já mudou: ao abrir,
    // refaz a contagem (o número anterior fica até o novo chegar).
    Future.microtask(() {
      if (mounted) ref.invalidate(notificacoesNaoLidasProvider);
    });
  }

  /// Volta para a tela anterior; sem pilha (link direto, toque no push) vai
  /// ao boletim.
  void _voltar(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaDestinoBoletim);
    }
  }

  void _recarregar() {
    ref.invalidate(notificacoesProvider);
    ref.invalidate(notificacoesNaoLidasProvider);
  }

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(notificacoesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificações'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _voltar(context),
        ),
      ),
      body: _corpo(context, valor),
    );
  }

  Widget _corpo(BuildContext context, AsyncValue<NotificacoesEstado> valor) {
    if (valor.isLoading) {
      // Atualizar (puxar, tentar de novo) mantém a lista na tela; a primeira
      // carga e a troca de sessão mostram o carregando, para nunca exibir a
      // lista de outra pessoa.
      if (!valor.isRefreshing || !valor.hasValue) return const LoadingView();
    } else if (valor.hasError) {
      return ErrorView(
        comoAppException(valor.error!),
        aoTentarDeNovo: () => _recarregar(),
      );
    }
    final estado = valor.value;
    if (estado == null) return const LoadingView();
    return _Conteudo(
      estado: estado,
      aoAtualizar: () async {
        _recarregar();
        try {
          await ref.read(notificacoesProvider.future);
        } on Object {
          // O erro aparece na própria tela.
        }
      },
    );
  }
}

class _Conteudo extends ConsumerStatefulWidget {
  const _Conteudo({required this.estado, required this.aoAtualizar});

  final NotificacoesEstado estado;
  final Future<void> Function() aoAtualizar;

  @override
  ConsumerState<_Conteudo> createState() => _ConteudoState();
}

class _ConteudoState extends ConsumerState<_Conteudo> {
  /// Há uma navegação a partir de um toque ainda aberta: toques seguintes
  /// são ignorados (senão empilhariam a mesma tela duas vezes).
  bool _navegando = false;

  Future<void> _marcarTodas(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(notificacoesProvider.notifier).marcarTodasComoLidas();
    } on Object catch (e) {
      _avisar(messenger, e);
    }
  }

  Future<void> _carregarMais(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(notificacoesProvider.notifier).carregarMais();
    } on Object catch (e) {
      _avisar(messenger, e);
    }
  }

  Future<void> _aoTocar(
    BuildContext context,
    WidgetRef ref,
    Notificacao n,
  ) async {
    if (_navegando) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final destino = destinoDaNotificacao(n);
    // Marcar é "melhor esforço": a linha muda na hora e a navegação não
    // espera o servidor nem depende dele.
    final marcando = n.lida
        ? null
        : ref.read(notificacoesProvider.notifier).marcarLida(n.id);
    if (destino == rotaDestinoBoletim) {
      // O boletim é uma aba: vai até ela em vez de empilhar a casca de novo.
      _navegando = true;
      router.go(destino!);
    } else if (destino != null) {
      _navegando = true;
      router.push<Object?>(destino).whenComplete(() => _navegando = false);
    }
    try {
      await marcando;
    } on Object catch (e) {
      _avisar(messenger, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = widget.estado;
    final itens = estado.itens;
    final lista = itens.isEmpty
        ? ListView(
            // Permite puxar para atualizar mesmo sem nada para mostrar.
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Você não tem notificações.')),
              ),
            ],
          )
        : ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            // Linhas + o rodapé "carregar mais" (quando há outra página).
            itemCount: itens.length + (estado.proximoAntesDeId == null ? 0 : 1),
            itemBuilder: (context, i) {
              if (i == itens.length) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: estado.carregandoMais
                      ? const LoadingView()
                      : Center(
                          child: OutlinedButton(
                            onPressed: () => _carregarMais(context, ref),
                            child: const Text('Carregar mais'),
                          ),
                        ),
                );
              }
              final n = itens[i];
              // Os ids são únicos na lista (a mesclagem descarta repetidos).
              return _Linha(
                key: ValueKey('notificacao-${n.id}'),
                notificacao: n,
                aoTocar: () => _aoTocar(context, ref, n),
              );
            },
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (estado.temNaoLidas)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextButton(
                onPressed: estado.marcandoTodas
                    ? null
                    : () => _marcarTodas(context, ref),
                child: const Text(_rotuloMarcarTodas),
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(onRefresh: widget.aoAtualizar, child: lista),
        ),
      ],
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha({super.key, required this.notificacao, required this.aoTocar});

  final Notificacao notificacao;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final n = notificacao;
    final tema = Theme.of(context);
    final icone = IconeQuadrado(
      Icons.notifications_outlined,
      tom: n.lida ? Tom.neutro : Tom.info,
    );
    return Cartao(
      margem: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
        leading: n.lida
            ? icone
            : Semantics(
                key: ValueKey('nao-lida-${n.id}'),
                label: 'Não lida',
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    icone,
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Icon(
                        Icons.circle,
                        size: 12,
                        color: tema.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
        title: Text(
          n.titulo,
          style: n.lida
              ? tema.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)
              : tema.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (n.mensagem.isNotEmpty) Text(n.mensagem),
            // Horário de parede: o texto mostra os campos como vieram,
            // sem conversão de fuso.
            Text(
              formatarDataHora(n.data),
              style: tema.textTheme.bodySmall?.copyWith(
                color: tema.colorScheme.outline,
              ),
            ),
          ],
        ),
        onTap: aoTocar,
      ),
    );
  }
}
