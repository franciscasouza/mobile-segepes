import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../data/models/notificacao.dart';
import '../aluno/boletim/boletim_providers.dart';
import '../aluno/solicitacoes/solicitacoes_page.dart' show comoAppException;
import '../aluno/solicitacoes/solicitacoes_providers.dart'
    show rotaDaSolicitacao;

/// Aba do boletim (destino das notificações de avaliação). É a mesma rota de
/// `router.dart`; repetida aqui para o roteador (que importa a página) não
/// virar uma dependência circular.
const rotaDestinoBoletim = '/aluno/boletim';

/// Para onde a notificação leva quando é tocada, ou `null` quando só deve ser
/// marcada como lida.
///
/// - `SolicitacaoAluno` com id válido (> 0): detalhe da solicitação;
/// - `Avaliacao`: boletim;
/// - qualquer outra coisa (ou solicitação sem id): sem destino.
String? destinoDaNotificacao(Notificacao n) {
  final id = n.entidadeRelacionadaId;
  return switch (n.entidadeRelacionadaTipo) {
    'SolicitacaoAluno' when id != null && id > 0 => rotaDaSolicitacao(id),
    'Avaliacao' => rotaDestinoBoletim,
    _ => null,
  };
}

// Sem repetição automática do Riverpod: quem decide repetir é o usuário
// ("Tentar novamente"), e só em erro transitório.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Quantidade de notificações não lidas (selo do sino). Reconstruída quando a
/// identidade da sessão muda (o usuário B nunca vê a contagem do A) e
/// invalidada quando o usuário lê, marca todas ou atualiza a lista. Sem
/// sessão de aluno nem chama a API.
final notificacoesNaoLidasProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final identidade = ref.watch(identidadeSessaoProvider);
  if (!identidade.startsWith('aluno:')) return 0;
  return ref.watch(notificacoesRepositoryProvider).contagemNaoLidas();
}, retry: _semRepeticao);

/// Notificações carregadas até agora, o cursor da próxima página e os
/// indicadores de operação em andamento.
class NotificacoesEstado {
  const NotificacoesEstado({
    required this.itens,
    this.proximoAntesDeId,
    this.carregandoMais = false,
    this.marcandoTodas = false,
  });

  /// Do `id` maior para o menor, sem ids repetidos.
  final List<Notificacao> itens;

  /// `null` quando não há mais páginas.
  final int? proximoAntesDeId;
  final bool carregandoMais;
  final bool marcandoTodas;

  bool get temNaoLidas => itens.any((n) => !n.lida);

  NotificacoesEstado copiar({
    List<Notificacao>? itens,
    Object? proximoAntesDeId = _igual,
    bool? carregandoMais,
    bool? marcandoTodas,
  }) => NotificacoesEstado(
    itens: itens ?? this.itens,
    proximoAntesDeId: identical(proximoAntesDeId, _igual)
        ? this.proximoAntesDeId
        : proximoAntesDeId as int?,
    carregandoMais: carregandoMais ?? this.carregandoMais,
    marcandoTodas: marcandoTodas ?? this.marcandoTodas,
  );
}

const Object _igual = Object();

/// Junta [novas] ao fim de [atuais]: um id que já está na lista fica como
/// está (inclusive o "lida" local) e o resultado fica em ordem de `id`
/// decrescente (a ordem em que o servidor devolve).
List<Notificacao> _mesclar(List<Notificacao> atuais, List<Notificacao> novas) {
  final vistos = <int>{};
  final unicos = <Notificacao>[
    for (final n in [...atuais, ...novas])
      if (vistos.add(n.id)) n,
  ];
  unicos.sort((a, b) => b.id.compareTo(a.id));
  return List.unmodifiable(unicos);
}

/// Lista paginada por cursor. Cada reconstrução (atualizar, troca de
/// identidade) começa uma nova "geração": respostas de operações iniciadas
/// numa geração anterior são descartadas.
///
/// Os métodos de ação lançam [AppException] (já traduzida); quem chama decide
/// como avisar o usuário.
class NotificacoesNotifier extends AsyncNotifier<NotificacoesEstado> {
  int _geracao = 0;
  final Set<int> _marcando = <int>{};

  @override
  Future<NotificacoesEstado> build() async {
    // Nova geração: ações em andamento da lista anterior passam a ser
    // descartadas. O Riverpod já ignora o resultado de uma construção
    // superada por outra.
    _geracao++;
    ref.watch(identidadeSessaoProvider);
    final repo = ref.watch(notificacoesRepositoryProvider);
    final pagina = await repo.listar();
    return NotificacoesEstado(
      itens: _mesclar(const [], pagina.itens),
      proximoAntesDeId: pagina.proximoAntesDeId,
    );
  }

  /// Estado atual quando a lista está pronta para ser alterada localmente
  /// (não durante uma recarga, que vai trazer o dado do servidor).
  NotificacoesEstado? get _atual =>
      state.isLoading || state.hasError ? null : state.value;

  bool _vale(int geracao) => ref.mounted && geracao == _geracao;

  void _marcarLocal(int id, {required bool lida}) {
    final atual = _atual;
    if (atual == null) return;
    state = AsyncData(
      atual.copiar(
        itens: [
          for (final n in atual.itens)
            if (n.id == id && n.lida != lida) _comLida(n, lida) else n,
        ],
      ),
    );
  }

  /// Busca a página seguinte (`antesDeId = proximoAntesDeId`). Sem efeito se
  /// não há cursor ou se já há uma busca em andamento.
  Future<void> carregarMais() async {
    final atual = _atual;
    final cursor = atual?.proximoAntesDeId;
    if (atual == null || cursor == null || atual.carregandoMais) return;
    final geracao = _geracao;
    state = AsyncData(atual.copiar(carregandoMais: true));
    try {
      final pagina = await ref
          .read(notificacoesRepositoryProvider)
          .listar(antesDeId: cursor);
      if (!_vale(geracao)) return;
      final agora = _atual;
      if (agora == null) return;
      state = AsyncData(
        agora.copiar(
          itens: _mesclar(agora.itens, pagina.itens),
          // Um cursor que não andou pararia na mesma página para sempre.
          proximoAntesDeId: pagina.proximoAntesDeId == cursor
              ? null
              : pagina.proximoAntesDeId,
          carregandoMais: false,
        ),
      );
    } on Object catch (e) {
      if (_vale(geracao)) {
        final agora = _atual;
        if (agora != null) {
          state = AsyncData(agora.copiar(carregandoMais: false));
        }
      }
      throw comoAppException(e);
    }
  }

  /// Marca a notificação como lida: a linha muda na hora e o servidor é
  /// avisado uma vez só (por id). `naoEncontrado` é ignorado (notificação de
  /// outro contexto); outra falha desfaz a marca local e é lançada.
  Future<void> marcarLida(int id) async {
    final atual = _atual;
    if (atual == null) return;
    final item = atual.itens.where((n) => n.id == id).firstOrNull;
    if (item == null || item.lida || !_marcando.add(id)) return;
    final geracao = _geracao;
    final identidade = ref.read(identidadeSessaoProvider);
    // A tela pode sair antes do servidor responder (tocar numa avaliação leva
    // ao boletim na hora): o notifier fica vivo até a contagem ser refeita.
    final vivo = ref.keepAlive();
    try {
      _marcarLocal(id, lida: true);
      try {
        await ref.read(notificacoesRepositoryProvider).marcarLida(id);
      } on Object catch (e) {
        final erro = comoAppException(e);
        if (erro.code != AppErrorCode.naoEncontrado) {
          if (_vale(geracao)) _marcarLocal(id, lida: false);
          throw erro;
        }
      } finally {
        _marcando.remove(id);
      }
      _refazerContagem(identidade);
    } finally {
      vivo.close();
    }
  }

  /// Invalida a contagem do selo, a menos que a sessão tenha mudado no meio
  /// da operação (a resposta é de outra identidade).
  void _refazerContagem(String identidade) {
    if (ref.mounted && ref.read(identidadeSessaoProvider) == identidade) {
      ref.invalidate(notificacoesNaoLidasProvider);
    }
  }

  /// Marca todas como lidas no servidor e, só depois do sucesso, na lista.
  Future<void> marcarTodasComoLidas() async {
    final atual = _atual;
    if (atual == null || atual.marcandoTodas) return;
    final geracao = _geracao;
    final identidade = ref.read(identidadeSessaoProvider);
    final vivo = ref.keepAlive();
    try {
      state = AsyncData(atual.copiar(marcandoTodas: true));
      try {
        await ref.read(notificacoesRepositoryProvider).marcarTodasLidas();
      } on Object catch (e) {
        if (_vale(geracao)) {
          final agora = _atual;
          if (agora != null) {
            state = AsyncData(agora.copiar(marcandoTodas: false));
          }
        }
        throw comoAppException(e);
      }
      if (!ref.mounted) return;
      _refazerContagem(identidade);
      final agora = _atual;
      if (geracao != _geracao || agora == null) {
        // A lista foi refeita no meio: o que ela tem pode ser anterior à
        // ação (ou ser de outra sessão). Não aplica a marca local.
        ref.invalidateSelf();
        return;
      }
      state = AsyncData(
        agora.copiar(
          itens: [for (final n in agora.itens) _comLida(n, true)],
          marcandoTodas: false,
        ),
      );
    } finally {
      vivo.close();
    }
  }
}

Notificacao _comLida(Notificacao n, bool lida) => Notificacao(
  id: n.id,
  titulo: n.titulo,
  mensagem: n.mensagem,
  data: n.data,
  lida: lida,
  tipo: n.tipo,
  entidadeRelacionadaId: n.entidadeRelacionadaId,
  entidadeRelacionadaTipo: n.entidadeRelacionadaTipo,
);

/// Notificações do aluno (SEM cache: offline vira erro com "Tentar
/// novamente", nunca lista antiga).
final notificacoesProvider =
    AsyncNotifierProvider.autoDispose<NotificacoesNotifier, NotificacoesEstado>(
      NotificacoesNotifier.new,
      retry: _semRepeticao,
    );
