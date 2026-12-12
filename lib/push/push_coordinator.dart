import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_providers.dart';
import '../features/auth/auth_controller.dart';
import '../features/notificacoes/notificacoes_providers.dart';
import '../features/shell/router.dart';
import 'push_service.dart';

const rotaNotificacoes = '/notificacoes';

/// Abre uma rota do app a partir de um push. Padrão: empilha sobre a tela
/// atual (como o sino) e não repete se a tela já está aberta. Sobrescrito nos
/// testes.
final pushNavegadorProvider = Provider<void Function(String rota)>(
  (ref) => (rota) {
    final router = ref.read(routerProvider);
    if (router.routeInformationProvider.value.uri.path == rota) return;
    unawaited(router.push<void>(rota));
  },
);

/// Liga o [PushService] à sessão. Vive durante todo o app (ver `app.dart`).
///
/// - `Autenticado`: envia o token do aparelho (uma vez por sessão/token; em
///   falha, tenta de novo no próximo `Autenticado` ou na renovação). Nunca
///   envia em `PrecisaTrocarSenha` (a API recusaria) e nunca desloga por
///   falha de envio.
/// - `NaoAutenticado`: só apaga o token LOCAL. O servidor já limpa o token do
///   aparelho no logout e, sem sessão, a API não pode ser chamada.
/// - Push em primeiro plano: refaz a contagem de não lidas.
/// - Toque: abre `/notificacoes`, só com a sessão `Autenticado`.
///
/// Nada vai ao log além de mensagens fixas (nunca token nem conteúdo).
class PushCoordinator {
  PushCoordinator(this._ref);

  final Ref _ref;
  final List<StreamSubscription<Object?>> _assinaturas = [];

  /// Serializa as operações com o serviço (iniciar, enviar, apagar).
  Future<void> _fila = Future<void>.value();

  /// Último par (contexto, token) aceito pelo servidor.
  (String, String)? _enviado;

  /// Toque que chegou antes de a sessão ser restaurada (abertura a frio).
  bool _toquePendente = false;

  bool get _vivo => _ref.mounted;

  PushService get _servico => _ref.read(pushServiceProvider);

  void iniciar() {
    final servico = _servico;
    // Assina ANTES de iniciar o serviço: os fluxos são broadcast.
    _assinaturas
      ..add(servico.tokenRenovado.listen(_aoRenovarToken, onError: _ignorar))
      ..add(servico.aoTocar.listen(_aoTocar, onError: _ignorar))
      ..add(servico.emPrimeiroPlano.listen(_aoReceber, onError: _ignorar));
    _enfileirar(servico.iniciar);
    _ref.listen<AuthState>(
      authControllerProvider,
      (_, estado) => _aoMudarSessao(estado),
      fireImmediately: true,
    );
  }

  void dispose() {
    for (final a in _assinaturas) {
      unawaited(a.cancel());
    }
    _assinaturas.clear();
  }

  void _ignorar(Object _) {}

  void _enfileirar(Future<void> Function() tarefa) {
    _fila = _fila.then((_) async {
      if (!_vivo) return;
      try {
        await tarefa();
      } catch (_) {
        developer.log('push: operação não concluída', name: 'push');
      }
    });
  }

  void _aoMudarSessao(AuthState estado) {
    switch (estado) {
      case Autenticado():
        _enfileirar(() => _enviarToken());
        if (_toquePendente) {
          _toquePendente = false;
          // Deixa o roteador terminar de sair da tela de carregamento.
          unawaited(
            Future<void>.delayed(Duration.zero, () {
              if (_vivo && _ref.read(authControllerProvider) is Autenticado) {
                _ref.read(pushNavegadorProvider)(rotaNotificacoes);
              }
            }),
          );
        }
      case NaoAutenticado():
        _toquePendente = false;
        _enviado = null;
        _enfileirar(_servico.apagarToken);
      case PrecisaTrocarSenha():
        _toquePendente = false;
      case AuthCarregando():
        break;
    }
  }

  void _aoRenovarToken(String token) =>
      _enfileirar(() => _enviarToken(token: token));

  /// Envia o token (o renovado, ou o atual do serviço) se a sessão está
  /// `Autenticado`. Falha de envio é só registrada: o próximo gatilho repete.
  Future<void> _enviarToken({String? token}) async {
    final contexto = _contextoAutenticado();
    if (contexto == null) return;
    final atual = token ?? await _servico.obterToken();
    if (atual == null || atual.isEmpty) return;
    if (_enviado == (contexto, atual)) return;
    // A sessão pode ter mudado durante a espera pelo serviço.
    if (!_vivo || _contextoAutenticado() != contexto) return;
    try {
      await _ref.read(notificacoesRepositoryProvider).definirPushToken(atual);
      _enviado = (contexto, atual);
    } catch (_) {
      developer.log('push: falha ao enviar token', name: 'push');
    }
  }

  /// Identifica a sessão `Autenticado` atual (contexto), ou `null`.
  String? _contextoAutenticado() {
    if (!_vivo) return null;
    final estado = _ref.read(authControllerProvider);
    if (estado is! Autenticado) return null;
    final c = estado.sessao.contextoAtual;
    return '${c.instituicaoId}:${c.perfil.name}';
  }

  void _aoReceber(PushRecebido _) {
    if (_contextoAutenticado() == null) return;
    _ref.invalidate(notificacoesNaoLidasProvider);
  }

  void _aoTocar(PushRecebido _) {
    if (!_vivo) return;
    switch (_ref.read(authControllerProvider)) {
      case Autenticado():
        _ref.read(pushNavegadorProvider)(rotaNotificacoes);
      case AuthCarregando():
        _toquePendente = true;
      case NaoAutenticado() || PrecisaTrocarSenha():
        break;
    }
  }
}

/// Coordenador de push, criado e iniciado na primeira leitura (o app lê em
/// `app.dart`) e encerrado com o `ProviderScope`.
final pushCoordinatorProvider = Provider<PushCoordinator>((ref) {
  final c = PushCoordinator(ref);
  ref.onDispose(c.dispose);
  c.iniciar();
  return c;
});
