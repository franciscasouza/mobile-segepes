import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../core/ui/error_view.dart';
import '../../core/ui/loading_view.dart';
import '../../core/ui/tema_provider.dart';
import '../../data/models/dispositivo.dart';
import '../../data/models/sessao.dart';
import '../aluno/carteirinha/carteirinha_page.dart' show iniciaisDoNome;
import '../aluno/solicitacoes/solicitacoes_page.dart' show comoAppException;
import '../auth/auth_controller.dart';
import '../notificacoes/notificacoes_providers.dart' show rotaDestinoBoletim;
import 'conta_providers.dart';

/// Rótulo em pt-BR de um tipo de push. Um tipo que o app não conhece aparece
/// com o texto que o servidor mandou, em vez de sumir.
String rotuloDoTipoDePush(String tipo) => switch (tipo) {
  'SolicitacaoAtualizada' => 'Atualização de solicitações',
  'NotaLancada' => 'Nota lançada',
  'AvisoInstitucional' => 'Avisos da instituição',
  _ => tipo,
};

/// Conta: pessoa, contexto, aparelhos, preferências de push e "Sair". Tela
/// cheia, FORA da casca das abas: tem o próprio `Scaffold` e `AppBar`, com
/// botão de voltar.
///
/// Nada de navegação manual depois de trocar de contexto ou sair: o
/// roteador reage ao `AuthState`.
class ContaPage extends ConsumerStatefulWidget {
  const ContaPage({super.key});

  @override
  ConsumerState<ContaPage> createState() => _ContaPageState();
}

class _ContaPageState extends ConsumerState<ContaPage> {
  bool _trocando = false;
  bool _saindo = false;

  /// Ids com revogação em andamento.
  final Set<int> _revogando = <int>{};

  /// Guardado para poder limpar avisos ao sair da tela (não se usa `context`
  /// no `dispose`).
  ScaffoldMessengerState? _messenger;

  /// Se a sessão ainda é um `Autenticado` (lido por `listenManual`: `ref` não
  /// pode ser usado no `dispose`).
  bool _autenticado = true;

  @override
  void initState() {
    super.initState();
    _autenticado = ref.read(authControllerProvider) is Autenticado;
    ref.listenManual(authControllerProvider, (_, novo) {
      _autenticado = novo is Autenticado;
      // A sessão terminou: o roteador leva ao login e nenhuma mensagem desta
      // tela pode ir junto.
      if (!_autenticado) _messenger?.clearSnackBars();
    });
  }

  /// Sair ou trocar de contexto em andamento: nada mais é disparado daqui e
  /// nenhum aviso desta tela deve aparecer (a próxima tela é outra).
  bool get _ocupado => _trocando || _saindo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    // Aviso desta tela não pode sobreviver até o login (o `ScaffoldMessenger`
    // é do app inteiro).
    if (!_autenticado) _messenger?.clearSnackBars();
    super.dispose();
  }

  void _voltar() {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaDestinoBoletim);
    }
  }

  /// Mostra [erro] uma vez, sem bloquear nada. Erros silenciosos (sessão
  /// inválida, cancelado) não viram aviso: o roteador cuida deles. Também não
  /// avisa quando a sessão já não é um `Autenticado` ou quando sair/troca de
  /// contexto está em andamento (a mensagem iria parar na tela seguinte);
  /// [daTroca] marca o aviso da própria troca de contexto.
  void _avisar(AppException erro, {bool daTroca = false}) {
    if (!mounted || erro.erroSilencioso || _saindo) return;
    if (_trocando && !daTroca) return;
    if (!_autenticado) return;
    _messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensagemDeErro(erro))));
  }

  Future<void> _atualizar() async {
    if (_ocupado) return;
    ref
      ..invalidate(meProvider)
      ..invalidate(dispositivosProvider)
      ..invalidate(preferenciasProvider);
    try {
      await Future.wait([
        ref.read(meProvider.future),
        ref.read(dispositivosProvider.future),
        ref.read(preferenciasProvider.future),
      ]);
    } on Object {
      // Cada erro aparece na própria seção.
    }
  }

  Future<void> _trocarContexto(ContextoApp contexto) async {
    if (_ocupado) return;
    _messenger?.clearSnackBars();
    setState(() => _trocando = true);
    try {
      await ref.read(authControllerProvider.notifier).trocarContexto(contexto);
    } on Object catch (e) {
      final erro = comoAppException(e);
      if (!mounted) return;
      // Se a sessão terminou (caminho fechado do controlador), o AuthState
      // já leva a mensagem para o login e o roteador está navegando: um
      // aviso aqui seria uma segunda mensagem, contraditória.
      if (!erro.erroSilencioso &&
          ref.read(authControllerProvider) is Autenticado) {
        _avisar(erro, daTroca: true);
        if (erro.code == AppErrorCode.perfilNaoDisponivel) {
          ref.invalidate(meProvider);
        }
      }
    } finally {
      if (mounted) setState(() => _trocando = false);
    }
  }

  Future<bool> _confirmar({
    required String titulo,
    required String texto,
    required String acao,
  }) async {
    final resposta = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(acao),
          ),
        ],
      ),
    );
    return resposta == true && mounted;
  }

  Future<void> _revogar(Dispositivo d, int indice) async {
    // O próprio aparelho não se revoga aqui: o caminho dele é "Sair".
    if (d.ehEsteDispositivo || _revogando.contains(d.id) || _ocupado) return;
    final nome = (d.modelo ?? '').trim().isEmpty ? d.plataforma : d.modelo!;
    final ok = await _confirmar(
      titulo: 'Revogar acesso?',
      texto:
          'O aparelho $nome será desconectado e precisará entrar '
          'novamente.',
      acao: 'Revogar',
    );
    if (!ok || _ocupado || !_revogando.add(d.id)) return;
    setState(() {});
    try {
      await ref.read(notificacoesRepositoryProvider).revogarDispositivo(d.id);
      // Saindo, não se pede a lista de novo (já sem token).
      if (mounted && !_saindo) ref.invalidate(dispositivosProvider);
    } on Object catch (e) {
      final erro = comoAppException(e);
      if (!mounted) return;
      if (erro.code == AppErrorCode.naoEncontrado) {
        // Já não existe: só atualiza a lista.
        if (!_saindo) ref.invalidate(dispositivosProvider);
      } else {
        _avisar(erro);
      }
    } finally {
      _revogando.remove(d.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _alternar(String tipo, bool ativo) async {
    if (_ocupado) return;
    try {
      await ref.read(preferenciasProvider.notifier).definir(tipo, ativo);
    } on Object catch (e) {
      _avisar(comoAppException(e));
    }
  }

  Future<void> _sair() async {
    if (_saindo) return;
    final ok = await _confirmar(
      titulo: 'Sair?',
      texto: 'Você precisará entrar novamente neste aparelho.',
      acao: 'Sair',
    );
    if (!ok || _ocupado) return;
    _messenger?.clearSnackBars();
    setState(() => _saindo = true);
    try {
      await ref.read(authControllerProvider.notifier).sair();
    } on Object catch (e) {
      // `sair()` não deveria lançar; se lançar, não vira erro solto: o botão
      // volta e o usuário é avisado (só se ainda estiver autenticado).
      _saindo = false;
      _avisar(comoAppException(e));
    } finally {
      if (mounted) setState(() => _saindo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final dispositivos = ref.watch(dispositivosProvider);
    final preferencias = ref.watch(preferenciasProvider);
    final versao = ref.watch(versaoAppProvider).value;
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Conta'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back),
          onPressed: _voltar,
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _atualizar,
        notificationPredicate: (n) =>
            !_ocupado && defaultScrollNotificationPredicate(n),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const SizedBox(height: 4),
            _secao<MeApp>(
              me,
              () => ref.invalidate(meProvider),
              (m) => Cartao(
                padding: EdgeInsets.zero,
                child: _Pessoa(me: m),
              ),
            ),
            ..._contextos(me, tema),
            _Titulo('Aparência', tema),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SeletorTema(),
            ),
            _Titulo('Aparelhos conectados', tema),
            _secao<List<Dispositivo>>(
              dispositivos,
              () => ref.invalidate(dispositivosProvider),
              (l) => Cartao(padding: EdgeInsets.zero, child: _aparelhos(l)),
            ),
            _Titulo('Notificações push', tema),
            _secao<PreferenciasEstado>(
              preferencias,
              () => ref.invalidate(preferenciasProvider),
              (e) => Cartao(padding: EdgeInsets.zero, child: _preferencias(e)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: coresDoTom(context, Tom.erro).fundo,
                  foregroundColor: coresDoTom(context, Tom.erro).texto,
                ),
                onPressed: _saindo ? null : _sair,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.logout, size: 20),
                    SizedBox(width: 8),
                    Text('Sair'),
                  ],
                ),
              ),
            ),
            if (versao != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Center(
                  child: Text(
                    'Versão $versao',
                    style: tema.textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Carregando, erro ou dado de uma seção. Uma recarga mantém o dado
  /// anterior na tela; a primeira carga e a troca de sessão mostram o
  /// carregando, para nunca exibir o dado de outra pessoa.
  Widget _secao<T>(
    AsyncValue<T> valor,
    VoidCallback aoTentarDeNovo,
    Widget Function(T) construir,
  ) {
    if (valor.isLoading) {
      if (!valor.isRefreshing || !valor.hasValue) {
        return const Padding(padding: EdgeInsets.all(24), child: LoadingView());
      }
    } else if (valor.hasError) {
      return ErrorView(
        comoAppException(valor.error!),
        aoTentarDeNovo: _ocupado ? null : aoTentarDeNovo,
      );
    }
    final dado = valor.value;
    if (dado == null) {
      return const Padding(padding: EdgeInsets.all(24), child: LoadingView());
    }
    return construir(dado);
  }

  List<Widget> _contextos(AsyncValue<MeApp> me, ThemeData tema) {
    if (me.isLoading && (!me.isRefreshing || !me.hasValue)) return const [];
    final dado = me.hasError ? null : me.value;
    if (dado == null) return const [];
    // Um perfil que o app não conhece não tem como ser escolhido.
    final lista = [
      for (final c in dado.contextosDisponiveis)
        if (c.perfil != PerfilApp.desconhecido) c,
    ];
    final indiceAtual = lista.indexOf(dado.contextoAtual);
    final ocupado = _trocando || _saindo;
    return [
      _Titulo('Contexto', tema),
      Cartao(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < lista.length; i++)
              ListTile(
                // Posição, não id: o servidor pode repetir instituições.
                key: ValueKey('contexto-$i'),
                enabled: !ocupado,
                selected: i == indiceAtual,
                title: Text(lista[i].nomeInstituicao),
                subtitle: Text(lista[i].perfil.rotulo),
                trailing: i == indiceAtual
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Atual'),
                          SizedBox(width: 4),
                          Icon(Icons.check),
                        ],
                      )
                    : null,
                leading: IconeQuadrado(
                  lista[i].perfil == PerfilApp.professor
                      ? Icons.menu_book_outlined
                      : Icons.school_outlined,
                ),
                onTap: ocupado || lista[i] == dado.contextoAtual
                    ? null
                    : () => _trocarContexto(lista[i]),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _aparelhos(List<Dispositivo> lista) {
    if (lista.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Nenhum aparelho conectado.'),
      );
    }
    final tema = Theme.of(context);
    return Column(
      children: [
        for (var i = 0; i < lista.length; i++)
          _linhaDoAparelho(lista[i], i, tema),
      ],
    );
  }

  Widget _linhaDoAparelho(Dispositivo d, int i, ThemeData tema) {
    final esteAparelho = d.ehEsteDispositivo;
    final modelo = (d.modelo ?? '').trim();
    final detalhes = [
      if (d.plataforma.isNotEmpty) d.plataforma,
      if ((d.versaoApp ?? '').isNotEmpty) 'versão ${d.versaoApp}',
    ].join(' · ');
    final acesso = d.ultimoAcessoEm;
    return ListTile(
      // Posição, não id: dois aparelhos com o mesmo id não podem colidir.
      key: ValueKey('dispositivo-$i'),
      selected: esteAparelho,
      leading: IconeQuadrado(
        d.plataforma.toLowerCase() == 'ios'
            ? Icons.phone_iphone
            : Icons.phone_android,
        tom: esteAparelho ? Tom.info : Tom.neutro,
      ),
      title: Text(
        modelo.isNotEmpty
            ? modelo
            : (d.plataforma.isNotEmpty ? d.plataforma : 'Aparelho'),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (esteAparelho)
            Text(
              'Este aparelho',
              style: tema.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          if (detalhes.isNotEmpty) Text(detalhes),
          if (acesso != null)
            Text('Último acesso: ${formatarDataHora(acesso)}'),
          if (esteAparelho)
            const Text('Para desconectar este aparelho, use "Sair".'),
        ],
      ),
      trailing: esteAparelho
          ? null
          : IconButton(
              key: ValueKey('revogar-dispositivo-$i'),
              tooltip: 'Revogar acesso',
              icon: const Icon(Icons.phonelink_erase),
              onPressed: _ocupado || _revogando.contains(d.id)
                  ? null
                  : () => _revogar(d, i),
            ),
    );
  }

  Widget _preferencias(PreferenciasEstado estado) {
    if (estado.itens.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Nenhuma preferência disponível.'),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < estado.itens.length; i++)
          SwitchListTile(
            key: ValueKey('preferencia-$i'),
            title: Text(rotuloDoTipoDePush(estado.itens[i].tipo)),
            value: estado.itens[i].ativo,
            onChanged:
                _ocupado || estado.salvando.contains(estado.itens[i].tipo)
                ? null
                : (v) => _alternar(estado.itens[i].tipo, v),
          ),
      ],
    );
  }
}

class _Pessoa extends StatelessWidget {
  const _Pessoa({required this.me});

  final MeApp me;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    leading: CircleAvatar(
      radius: 22,
      backgroundColor: coresDoTom(context, Tom.info).fundo,
      foregroundColor: Theme.of(context).colorScheme.primary,
      child: ExcludeSemantics(
        child: Text(
          iniciaisDoNome(me.nome),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    // Exatamente como o servidor mandou (o CPF já vem mascarado).
    title: Text(me.nome),
    subtitle: Text(me.cpfMascarado),
  );
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto, this.tema);

  final String texto;
  final ThemeData tema;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
    child: Text(
      texto,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        color: tema.colorScheme.outline,
      ),
    ),
  );
}
