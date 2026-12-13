import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
import '../../../core/ui/error_view.dart';
import '../../../data/models/solicitacao.dart';
import 'solicitacoes_page.dart'
    show VistaAssincrona, comoAppException, tomDoStatus;
import 'solicitacoes_providers.dart';

const _limiteMensagem = 2000;
const _autorAluno = 'Você';
const _autorSecretaria = 'Secretaria';
const _msgIndisponivel = 'Documento indisponível no momento.';

/// Detalhe de uma solicitação: dados, mensagens, envio de mensagem, cancelar
/// e baixar o documento. Tela cheia (fora da casca das abas).
class SolicitacaoDetalhePage extends ConsumerWidget {
  const SolicitacaoDetalhePage({super.key, required this.id});

  /// Lê o id do caminho. Id ilegível vira 0 (a tela não chama a API).
  factory SolicitacaoDetalhePage.daRota(GoRouterState state) =>
      SolicitacaoDetalhePage(
        id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
      );

  final int id;

  /// Volta para a tela anterior; em link direto (push, deep link) vai à lista.
  void _voltar(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaSolicitacoes);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget corpo;
    if (id <= 0) {
      // Sem id válido não há o que buscar (o servidor responderia 404).
      corpo = const ErrorView(
        AppException(
          code: AppErrorCode.naoEncontrado,
          message: 'Este item não existe mais.',
        ),
      );
    } else {
      corpo = VistaAssincrona(
        valor: ref.watch(solicitacaoDetalheProvider(id)),
        aoTentarDeNovo: () => ref.invalidate(solicitacaoDetalheProvider(id)),
        construir: (d) => _DetalheCorpo(detalhe: d),
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _voltar(context)),
        title: const Text('Solicitação'),
      ),
      body: corpo,
    );
  }
}

class _DetalheCorpo extends ConsumerStatefulWidget {
  const _DetalheCorpo({required this.detalhe});

  final SolicitacaoDetalhe detalhe;

  @override
  ConsumerState<_DetalheCorpo> createState() => _DetalheCorpoState();
}

class _DetalheCorpoState extends ConsumerState<_DetalheCorpo> {
  final _mensagem = TextEditingController();

  // Uma flag por ação: travam ANTES do primeiro `await`, então um segundo
  // toque (antes mesmo do rebuild) não dispara a ação de novo.
  bool _enviando = false;
  bool _cancelando = false;
  bool _baixando = false;

  /// Erro de validação do campo (vazio/longo): vive no próprio campo.
  String? _erroMensagem;

  /// Recusa do servidor ao enviar: aviso FORA da caixa, que sobrevive ao
  /// recarregamento (a caixa some se a solicitação foi encerrada no meio).
  String? _avisoEnvio;
  String? _erroCancelar;
  String? _erroDownload;

  /// O último erro do download pode dar certo se repetido.
  bool _repetirDownload = false;

  SolicitacaoDetalhe get _d => widget.detalhe;

  @override
  void dispose() {
    _mensagem.dispose();
    super.dispose();
  }

  Future<void> _recarregar() async {
    ref.invalidate(solicitacaoDetalheProvider(_d.id));
    try {
      await ref.read(solicitacaoDetalheProvider(_d.id).future);
    } on Object {
      // O erro aparece na própria tela.
    }
  }

  Future<void> _enviarMensagem() async {
    if (_enviando) return;
    final texto = _mensagem.text.trim();
    if (texto.isEmpty) {
      setState(() => _erroMensagem = 'Escreva uma mensagem.');
      return;
    }
    if (texto.length > _limiteMensagem) {
      setState(
        () => _erroMensagem =
            'A mensagem pode ter até $_limiteMensagem caracteres.',
      );
      return;
    }
    setState(() {
      _enviando = true;
      _erroMensagem = null;
      _avisoEnvio = null;
    });
    final repo = ref.read(alunoRepositoryProvider);
    final container = ref.container;
    final id = _d.id;
    try {
      await repo.enviarMensagem(id, texto);
    } on Object catch (erro) {
      if (!mounted) return;
      final e = comoAppException(erro);
      setState(() {
        _enviando = false;
        _avisoEnvio = e.erroSilencioso ? null : mensagemDeErro(e);
      });
      // Solicitação encerrada no meio: o detalhe muda, recarrega.
      if (e.code == AppErrorCode.requisicaoInvalida) {
        container.invalidate(solicitacaoDetalheProvider(id));
      }
      return;
    }
    container
      ..invalidate(solicitacaoDetalheProvider(id))
      ..invalidate(solicitacoesProvider);
    if (!mounted) return;
    _mensagem.clear();
    setState(() => _enviando = false);
  }

  Future<void> _cancelar() async {
    if (_cancelando) return;
    setState(() {
      _cancelando = true;
      _erroCancelar = null;
    });
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Cancelar esta solicitação?'),
        content: const Text('Esta ação não pode ser desfeita.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Não'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Sim, cancelar'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmou != true) {
      setState(() => _cancelando = false);
      return;
    }
    final repo = ref.read(alunoRepositoryProvider);
    final container = ref.container;
    final id = _d.id;
    String? erro;
    try {
      await repo.cancelarSolicitacao(id);
    } on Object catch (e) {
      final ex = comoAppException(e);
      erro = ex.erroSilencioso ? null : mensagemDeErro(ex);
    }
    // Com sucesso ou não, o estado do servidor pode ter mudado.
    container
      ..invalidate(solicitacaoDetalheProvider(id))
      ..invalidate(solicitacoesProvider);
    if (!mounted) return;
    setState(() {
      _cancelando = false;
      _erroCancelar = erro;
    });
  }

  Future<void> _baixar() async {
    if (_baixando) return;
    setState(() {
      _baixando = true;
      _erroDownload = null;
      _repetirDownload = false;
    });
    final repo = ref.read(alunoRepositoryProvider);
    final abridor = ref.read(abridorDeArquivoProvider);
    String? erro;
    var repetir = false;
    try {
      // Sempre pergunta ao servidor: o PDF pode ter sido substituído.
      final arquivo = await repo.baixarArquivo(_d.id);
      // Tela fechada no meio do download: não abre nada.
      if (!mounted) return;
      await abridor.abrir(arquivo);
    } on ArquivoNaoAbertoException {
      erro = ArquivoNaoAbertoException.mensagem;
    } on Object catch (e) {
      final ex = comoAppException(e);
      if (!ex.erroSilencioso) {
        erro = ex.code == AppErrorCode.naoEncontrado
            ? _msgIndisponivel
            : mensagemDeErro(ex);
        repetir = ex.repetivel;
      }
    }
    if (!mounted) return;
    setState(() {
      _baixando = false;
      _erroDownload = erro;
      _repetirDownload = repetir;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final d = _d;
    final finalidade = d.finalidade?.trim() ?? '';
    final resposta = d.resposta?.trim() ?? '';
    final previstaPara = d.previstaPara;
    return RefreshIndicator(
      onRefresh: _recarregar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(rotuloTipoSolicitacao(d.tipo), style: tema.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Protocolo ${d.protocolo}'),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Etiqueta(rotuloStatus(d.status), tom: tomDoStatus(d.status)),
          ),
          const SizedBox(height: 16),
          _Secao('Criada em', formatarDataHora(d.criadaEm)),
          if (previstaPara != null)
            _Secao('Previsão', formatarDataHora(previstaPara)),
          _Secao('Descrição', d.descricao),
          if (finalidade.isNotEmpty) _Secao('Finalidade', finalidade),
          if (resposta.isNotEmpty) _Secao('Resposta da secretaria', resposta),
          if (d.temArquivo) _secaoDownload(context),
          const SizedBox(height: 8),
          Text('Mensagens', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (d.mensagens.isEmpty)
            const Text('Nenhuma mensagem.')
          else
            for (final (i, m) in d.mensagens.indexed)
              // Posição, não conteúdo: mensagens podem se repetir.
              _Bolha(key: ValueKey('mensagem-$i'), mensagem: m),
          // Junto da caixa (ou no lugar dela, se a solicitação foi encerrada):
          // com conversa longa, é onde o usuário está olhando ao enviar.
          if (_avisoEnvio != null) _avisoDeEnvio(context),
          if (d.podeEnviarMensagem) _caixaDeMensagem(context),
          if (d.podeCancelar) _botaoCancelar(context),
        ],
      ),
    );
  }

  Widget _secaoDownload(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: _baixando ? null : _baixar,
            icon: _baixando
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            label: Text(
              _repetirDownload ? 'Tentar novamente' : 'Baixar documento',
            ),
          ),
          if (_erroDownload != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _erroDownload!,
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _avisoDeEnvio(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(
        _avisoEnvio!,
        style: tema.textTheme.bodyMedium?.copyWith(
          color: tema.colorScheme.error,
        ),
      ),
    );
  }

  Widget _caixaDeMensagem(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('campo-mensagem'),
            controller: _mensagem,
            readOnly: _enviando,
            maxLength: _limiteMensagem,
            minLines: 1,
            maxLines: 5,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Mensagem para a secretaria',
              border: const OutlineInputBorder(),
              errorText: _erroMensagem,
            ),
            onChanged: (_) {
              if (_erroMensagem != null) setState(() => _erroMensagem = null);
            },
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _enviando ? null : _enviarMensagem,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_enviando) ...[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                ],
                const Text('Enviar mensagem'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _botaoCancelar(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            onPressed: _cancelando ? null : _cancelar,
            child: const Text('Cancelar solicitação'),
          ),
          if (_erroCancelar != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _erroCancelar!,
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Secao extends StatelessWidget {
  const _Secao(this.titulo, this.texto);

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: tema.textTheme.labelMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(texto, style: tema.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _Bolha extends StatelessWidget {
  const _Bolha({super.key, required this.mensagem});

  final MensagemSolicitacao mensagem;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // O servidor manda "Você" ou "Secretaria"; qualquer outro valor é tratado
    // como a secretaria (nunca se mostra um nome vindo de fora).
    final doAluno = mensagem.autor == _autorAluno;
    // Na bolha azul do aluno, texto branco; na da secretaria, a cor do tema.
    final Color? cor = doAluno ? const Color(0xFFFFFFFF) : null;
    return Align(
      alignment: doAluno ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: doAluno ? tema.colorScheme.primary : tema.colorScheme.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(doAluno ? 12 : 4),
            bottomRight: Radius.circular(doAluno ? 4 : 12),
          ),
          border: doAluno
              ? null
              : Border.all(color: tema.colorScheme.outlineVariant),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: doAluno ? const Color(0xFFFFFFFF) : null),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                doAluno ? _autorAluno : _autorSecretaria,
                style: tema.textTheme.labelMedium?.copyWith(color: cor),
              ),
              const SizedBox(height: 2),
              Text(
                mensagem.texto,
                style: tema.textTheme.bodyMedium?.copyWith(color: cor),
              ),
              const SizedBox(height: 4),
              Text(
                formatarDataHora(mensagem.em),
                style: tema.textTheme.labelSmall?.copyWith(color: cor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
