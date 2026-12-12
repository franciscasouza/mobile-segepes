import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ui/error_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../data/cache/cached_fetch.dart';
import '../../../data/models/aluno_turma.dart';
import '../../../data/models/solicitacao.dart';
import '../../../app_providers.dart';
import '../boletim/boletim_providers.dart';
import 'solicitacoes_page.dart' show comoAppException;
import 'solicitacoes_providers.dart';

const _limiteDescricao = 1000;
const _limiteFinalidade = 500;

const _avisoAnexo =
    'Este documento pode exigir anexo; entregue-o na secretaria.';

/// Nomes (como o servidor os lê) dos tipos legados, na ordem do guia. Usados
/// só quando o catálogo da instituição está vazio ou indisponível.
const _tiposLegados = <String>[
  'SegundaViaDeclaracao',
  'HistoricoEscolarOficial',
  'DeclaracaoEspecial',
  'AtestadoConclusao',
  'Transferencia',
  'TrancamentoMatricula',
  'RevisaoNota',
  'JustificativaFalta',
  'Outros',
];

/// Formulário de nova solicitação. Tela cheia (fora da casca das abas).
///
/// Criar NÃO é idempotente: o botão fica travado enquanto a chamada está em
/// andamento (flag, não só `onPressed: null`) e uma falha nunca é repetida
/// sozinha; o formulário mantém o conteúdo e o usuário aperta de novo.
class NovaSolicitacaoPage extends ConsumerStatefulWidget {
  const NovaSolicitacaoPage({super.key});

  @override
  ConsumerState<NovaSolicitacaoPage> createState() =>
      _NovaSolicitacaoPageState();
}

class _NovaSolicitacaoPageState extends ConsumerState<NovaSolicitacaoPage> {
  final _descricao = TextEditingController();
  final _finalidade = TextEditingController();

  int? _tipoId;
  String? _tipoLegado;
  String? _erroTipo;
  String? _erroDescricao;
  String? _erroEnvio;
  bool _enviando = false;

  @override
  void dispose() {
    _descricao.dispose();
    _finalidade.dispose();
    super.dispose();
  }

  void _voltar() {
    // Com a criação em andamento o usuário fica: ao terminar, vai ao detalhe.
    if (_enviando) return;
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaSolicitacoes);
    }
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    // A MESMA derivação do `build`: o formulário só aparece com o catálogo
    // carregado; vazio -> tipo legado, nunca "indisponível" -> legado.
    final catalogo = ref.read(tiposDocumentoProvider).value;
    if (catalogo == null) return;
    final usaCatalogo = catalogo.isNotEmpty;
    final descricao = _descricao.text.trim();
    final finalidade = _finalidade.text.trim();

    final erroDescricao = descricao.isEmpty
        ? 'Descreva o que você precisa.'
        // O servidor conta em UTF-16 (como `String.length`).
        : descricao.length > _limiteDescricao
        ? 'A descrição pode ter até $_limiteDescricao caracteres.'
        : null;
    final erroTipo = (usaCatalogo ? _tipoId : _tipoLegado) == null
        ? 'Escolha o tipo de documento.'
        : null;
    if (finalidade.length > _limiteFinalidade) {
      setState(
        () => _erroEnvio =
            'A finalidade pode ter até $_limiteFinalidade caracteres.',
      );
      return;
    }
    if (erroDescricao != null || erroTipo != null) {
      setState(() {
        _erroDescricao = erroDescricao;
        _erroTipo = erroTipo;
        _erroEnvio = null;
      });
      return;
    }

    // Trava ANTES do primeiro `await`: um segundo toque cai no `return` acima.
    setState(() {
      _enviando = true;
      _erroDescricao = null;
      _erroTipo = null;
      _erroEnvio = null;
    });
    final repo = ref.read(alunoRepositoryProvider);
    final container = ref.container;
    final escolhida = ref.read(alunoTurmaSelecionadaProvider);
    final turmasFuturo = escolhida == null
        ? ref.read(turmasProvider.future)
        : null;
    final SolicitacaoResumo criada;
    try {
      // Sem `alunoTurmaId` o servidor grava a solicitação sem matrícula e a
      // secretaria perde o gerador automático da declaração. Indisponível:
      // omite (nunca bloqueia a criação).
      final alunoTurmaId = escolhida ?? await _turmaAtiva(turmasFuturo);
      criada = await repo.criarSolicitacao(
        NovaSolicitacao(
          descricao: descricao,
          finalidade: finalidade.isEmpty ? null : finalidade,
          tipo: usaCatalogo ? null : _tipoLegado,
          tipoDocumentoSolicitacaoId: usaCatalogo ? _tipoId : null,
          alunoTurmaId: alunoTurmaId,
        ),
      );
    } on Object catch (erro) {
      if (!mounted) return;
      final e = comoAppException(erro);
      setState(() {
        _enviando = false;
        // Silencioso (sessão inválida): o roteador leva ao login.
        _erroEnvio = e.erroSilencioso ? null : mensagemDeErro(e);
      });
      return;
    }
    // A lista muda mesmo que o usuário já tenha saído desta tela.
    container.invalidate(solicitacoesProvider);
    if (!mounted) return;
    // Troca a rota do formulário: "voltar" não devolve um formulário cheio.
    context.pushReplacement(rotaDaSolicitacao(criada.id));
  }

  /// `alunoTurmaId` da matrícula marcada como ativa nas matrículas já
  /// compartilhadas; `null` se indisponíveis, vazias ou sem nenhuma ativa.
  Future<int?> _turmaAtiva(Future<Loaded<List<TurmaAluno>>>? futuro) async {
    if (futuro == null) return null;
    try {
      final turmas = (await futuro).data;
      for (final t in turmas) {
        if (t.ativa) return t.alunoTurmaId;
      }
    } on Object {
      // Matrículas indisponíveis não impedem a solicitação.
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tipos = ref.watch(tiposDocumentoProvider);
    // Mantém as matrículas carregadas (e já pedidas) para o envio.
    ref.watch(turmasProvider);
    final catalogo = tipos.value;
    final erro = tipos.error;
    final Widget corpo;
    if (catalogo != null) {
      // Catálogo carregado (mesmo que uma nova busca tenha falhado): vazio
      // -> tipo legado obrigatório; senão, só os tipos do catálogo.
      corpo = _formulario(context, catalogo);
    } else if (erro == null) {
      corpo = const LoadingView();
    } else {
      // Catálogo indisponível NÃO vira lista legada: o pedido sairia sem o
      // tipo do catálogo da instituição. Silencioso (sessão) não desenha nada.
      corpo = ErrorView(
        comoAppException(erro),
        aoTentarDeNovo: () => ref.invalidate(tiposDocumentoProvider),
      );
    }
    return PopScope(
      canPop: !_enviando,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _voltar),
          title: const Text('Nova solicitação'),
        ),
        body: corpo,
      ),
    );
  }

  Widget _formulario(BuildContext context, List<TipoDocumento> catalogo) {
    final tema = Theme.of(context);
    final usaCatalogo = catalogo.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Tipo de documento', style: tema.textTheme.titleMedium),
        const SizedBox(height: 4),
        if (usaCatalogo)
          for (final (i, t) in catalogo.indexed)
            _OpcaoDeTipo(
              key: ValueKey('tipo-$i'),
              titulo: t.nome,
              descricao: t.descricao,
              aviso: t.exigeAnexoAluno ? _avisoAnexo : null,
              selecionado: _tipoId == t.id,
              aoTocar: _enviando
                  ? null
                  : () => setState(() {
                      _tipoId = t.id;
                      _erroTipo = null;
                    }),
            )
        else
          for (final (i, nome) in _tiposLegados.indexed)
            _OpcaoDeTipo(
              key: ValueKey('tipo-$i'),
              titulo: rotuloTipoSolicitacao(nome),
              selecionado: _tipoLegado == nome,
              aoTocar: _enviando
                  ? null
                  : () => setState(() {
                      _tipoLegado = nome;
                      _erroTipo = null;
                    }),
            ),
        if (_erroTipo != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _erroTipo!,
              style: tema.textTheme.bodySmall?.copyWith(
                color: tema.colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('campo-descricao'),
          controller: _descricao,
          readOnly: _enviando,
          maxLength: _limiteDescricao,
          minLines: 3,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Descrição',
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
            errorText: _erroDescricao,
          ),
          onChanged: (_) {
            if (_erroDescricao != null) setState(() => _erroDescricao = null);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('campo-finalidade'),
          controller: _finalidade,
          readOnly: _enviando,
          maxLength: _limiteFinalidade,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Finalidade (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
        if (_erroEnvio != null) ...[
          const SizedBox(height: 8),
          Text(
            _erroEnvio!,
            style: tema.textTheme.bodyMedium?.copyWith(
              color: tema.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _enviando ? null : _enviar,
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
              const Text('Enviar solicitação'),
            ],
          ),
        ),
      ],
    );
  }
}

class _OpcaoDeTipo extends StatelessWidget {
  const _OpcaoDeTipo({
    super.key,
    required this.titulo,
    required this.selecionado,
    required this.aoTocar,
    this.descricao,
    this.aviso,
  });

  final String titulo;
  final String? descricao;
  final String? aviso;
  final bool selecionado;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final detalhe = descricao?.trim() ?? '';
    return Semantics(
      inMutuallyExclusiveGroup: true,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        selected: selecionado,
        leading: Icon(
          selecionado
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked,
        ),
        title: Text(titulo),
        subtitle: detalhe.isEmpty && aviso == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (detalhe.isNotEmpty) Text(detalhe),
                  if (aviso != null)
                    Text(
                      aviso!,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.tertiary,
                      ),
                    ),
                ],
              ),
        onTap: aoTocar,
      ),
    );
  }
}
