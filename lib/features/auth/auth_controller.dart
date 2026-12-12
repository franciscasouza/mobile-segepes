import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../../data/models/sessao.dart';

const mensagemSessaoExpirada = 'Sua sessão expirou. Entre novamente.';
const _mensagemPerfilIndisponivel =
    'Este perfil não está disponível no aplicativo.';
const _mensagemContextoFalhou =
    'Não foi possível trocar de contexto. Entre novamente.';

/// Estado de autenticação do app. Sem `toString`: nunca imprime a sessão.
sealed class AuthState {
  const AuthState();
}

/// Ainda não se sabe (início do app, antes de `restaurar` terminar).
class AuthCarregando extends AuthState {
  const AuthCarregando();
}

class NaoAutenticado extends AuthState {
  const NaoAutenticado({this.mensagem});

  /// Aviso para a tela de login (sessão expirada, erro do servidor).
  final String? mensagem;
}

/// Sessão válida, mas o servidor exige trocar a senha antes de qualquer outra
/// coisa.
class PrecisaTrocarSenha extends AuthState {
  const PrecisaTrocarSenha(this.sessao);

  final SessaoApp sessao;
}

class Autenticado extends AuthState {
  /// [me] fica `null` enquanto não foi buscado (ou quando a busca falhou por
  /// falta de conexão/servidor).
  const Autenticado(this.sessao, {this.me});

  final SessaoApp sessao;
  final MeApp? me;
}

/// Login, restauração, troca de senha/contexto e logout.
///
/// Nunca escreve em log nem coloca CPF, senha ou token em mensagens ou
/// estado. As falhas das ações do usuário são relançadas como
/// [AppException] para a tela mostrar a `message`.
class AuthController extends Notifier<AuthState> {
  /// Sobe a cada mudança de estado: resultado de uma chamada que terminou
  /// depois de o estado ter mudado (logout, expiração) é descartado.
  int _epoca = 0;

  /// Sobe só quando a sessão TERMINA (logout, expiração, novo login). Um
  /// resultado do servidor que chega depois disso não pode ressuscitar a
  /// sessão; mudanças de estado benignas (por exemplo o `me` do `restaurar`)
  /// não contam.
  int _geracao = 0;

  @override
  AuthState build() => const AuthCarregando();

  void _definir(AuthState novo) {
    if (!ref.mounted) return;
    _epoca++;
    if (novo is NaoAutenticado) _geracao++;
    state = novo;
  }

  /// Lança `sessaoInvalida` se a sessão terminou desde a geração [g].
  void _exigirSessaoViva(int g) {
    if (g != _geracao) {
      throw const AppException(
        code: AppErrorCode.sessaoInvalida,
        message: mensagemSessaoExpirada,
      );
    }
  }

  /// Salva [sessao] sem ressuscitar uma sessão que terminou: confere antes e
  /// depois da escrita (se terminou no meio, apaga de novo).
  Future<void> _salvarSeViva(SessaoApp sessao, int g) async {
    final sessions = ref.read(sessionStoreProvider);
    _exigirSessaoViva(g);
    try {
      await sessions.save(sessao);
    } catch (_) {
      throw mapError();
    }
    if (g != _geracao) {
      try {
        await sessions.clear();
      } catch (_) {}
      _exigirSessaoViva(g);
    }
  }

  bool _perfilDesconhecido(SessaoApp s) =>
      s.contextoAtual.perfil == PerfilApp.desconhecido;

  AuthState _estadoDe(SessaoApp sessao) =>
      sessao.deveTrocarSenha ? PrecisaTrocarSenha(sessao) : Autenticado(sessao);

  /// Lê a sessão guardada e confere com o servidor. Nunca deixa o estado em
  /// [AuthCarregando] e nunca lança.
  Future<void> restaurar() async {
    final sessions = ref.read(sessionStoreProvider);
    SessaoApp? sessao;
    try {
      sessao = await sessions.load();
    } catch (_) {
      // Keystore indisponível: trata como sem sessão, sem apagar nada.
      _definir(const NaoAutenticado());
      return;
    }
    if (sessao == null) {
      _definir(const NaoAutenticado());
      return;
    }

    if (_perfilDesconhecido(sessao)) {
      await _encerrarPorExpiracao(mensagem: _mensagemPerfilIndisponivel);
      return;
    }

    // Estado provisório com a sessão guardada; o servidor confirma abaixo.
    _definir(_estadoDe(sessao));
    final epoca = _epoca;

    final MeApp me;
    try {
      me = await ref.read(meApiProvider).me();
    } on AppException catch (e) {
      if (epoca != _epoca) return;
      if (e.code == AppErrorCode.sessaoInvalida) {
        await _encerrarPorExpiracao();
      }
      // Offline, 5xx e manutenção: segue com a sessão guardada.
      return;
    } catch (_) {
      return;
    }
    if (epoca != _epoca) return;
    _definir(
      me.deveTrocarSenha
          ? PrecisaTrocarSenha(sessao)
          : Autenticado(sessao, me: me),
    );
  }

  /// Rede de segurança de quem dispara [restaurar] sem aguardar: se ele
  /// lançar por algum motivo inesperado, o app não pode ficar em
  /// [AuthCarregando] para sempre. Só age nesse estado; não apaga a sessão
  /// guardada (a próxima abertura tenta restaurar de novo).
  void falhaNaRestauracao() {
    if (state is AuthCarregando) _definir(const NaoAutenticado());
  }

  /// Login. Em falha, relança a [AppException] (a tela mostra a `message` e
  /// mantém o CPF digitado).
  Future<void> entrar({required String cpf, required String senha}) async {
    _geracao++; // um novo login encerra qualquer chamada da sessão anterior
    final SessaoApp sessao;
    try {
      final device = await ref.read(deviceInfoProvider).describe();
      final instalacaoId = await ref.read(sessionStoreProvider).instalacaoId();
      sessao = await ref
          .read(authApiProvider)
          .login(
            cpf: cpf,
            senha: senha,
            instalacaoId: instalacaoId,
            device: device,
          );
    } on AppException catch (e) {
      if (e.code == AppErrorCode.credenciaisInvalidas ||
          e.code == AppErrorCode.perfilNaoDisponivel) {
        _definir(NaoAutenticado(mensagem: e.message));
      }
      rethrow;
    } catch (_) {
      throw mapError();
    }

    if (_perfilDesconhecido(sessao)) {
      _definir(const NaoAutenticado(mensagem: _mensagemPerfilIndisponivel));
      throw const AppException(
        code: AppErrorCode.perfilNaoDisponivel,
        message: _mensagemPerfilIndisponivel,
      );
    }

    try {
      // Cache do usuário anterior some ANTES de a nova sessão existir.
      await ref.read(limparCachesProvider)();
      await ref.read(sessionStoreProvider).save(sessao);
    } catch (_) {
      throw mapError();
    }
    _definir(_estadoDe(sessao));
  }

  /// Troca a senha (obrigatória ou voluntária). Em falha, relança e mantém o
  /// estado. Se a sessão terminar durante a chamada, lança `sessaoInvalida`.
  Future<void> trocarSenha({
    required String senhaAtual,
    required String novaSenha,
    required String confirmar,
  }) async {
    final g = _geracao;
    final SessaoApp sessao;
    try {
      sessao = await ref
          .read(meApiProvider)
          .trocarSenha(
            senhaAtual: senhaAtual,
            novaSenha: novaSenha,
            confirmarSenha: confirmar,
          );
    } on AppException {
      rethrow;
    } catch (_) {
      throw mapError();
    }
    await _salvarSeViva(sessao, g);
    _definir(_estadoDe(sessao));
  }

  /// Troca instituição/perfil. Nunca envia um perfil desconhecido. Em falha
  /// da API (por exemplo, perfil indisponível) relança e mantém o contexto
  /// anterior. Se o cache não puder ser apagado, falha FECHADO: encerra a
  /// sessão local sem expor o contexto novo.
  Future<void> trocarContexto(ContextoApp contexto) async {
    if (contexto.perfil == PerfilApp.desconhecido) {
      throw const AppException(
        code: AppErrorCode.requisicaoInvalida,
        message: 'Este perfil não está disponível no app.',
      );
    }
    final g = _geracao;
    final SessaoApp sessao;
    try {
      sessao = await ref.read(meApiProvider).trocarContexto(contexto);
    } on AppException {
      rethrow;
    } catch (_) {
      throw mapError();
    }
    _exigirSessaoViva(g);
    try {
      // O conteúdo muda com o contexto: o cache some ANTES da nova sessão.
      await ref.read(limparCachesProvider)();
    } catch (_) {
      if (g == _geracao) {
        await _encerrarPorExpiracao(mensagem: _mensagemContextoFalhou);
      }
      throw const AppException(
        code: AppErrorCode.erroInterno,
        message: _mensagemContextoFalhou,
      );
    }
    await _salvarSeViva(sessao, g);
    _definir(_estadoDe(sessao));
  }

  /// Sai. A limpeza local acontece sempre, mesmo que a chamada ao servidor
  /// falhe (sem rede, por exemplo).
  Future<void> sair() async {
    _geracao++; // chamadas em andamento não podem ressuscitar a sessão
    try {
      await ref.read(meApiProvider).logout();
    } catch (_) {
      // Não impede a limpeza local.
    }
    try {
      await ref.read(sessionStoreProvider).clear();
    } catch (_) {}
    await _rodarGanchos();
    _definir(const NaoAutenticado());
  }

  /// Chamado pelo interceptor quando o refresh foi recusado: a sessão já foi
  /// apagada por ele. Não chama a API.
  void sessaoExpirou() {
    _definir(const NaoAutenticado(mensagem: mensagemSessaoExpirada));
    unawaited(_rodarGanchos());
  }

  /// Chamado pelo interceptor quando o servidor responde
  /// `403 SENHA_TROCA_OBRIGATORIA` no meio da sessão (por exemplo, a senha
  /// expirou num login pelo site). Só age em [Autenticado]: leva a
  /// [PrecisaTrocarSenha] com a sessão guardada, sem chamar a API e sem
  /// limpar o cache (é o mesmo usuário). Nos demais estados é no-op, então
  /// um segundo `403` não muda nada.
  Future<void> senhaTrocaExigida() async {
    if (state is! Autenticado) return;
    final epoca = _epoca;
    final SessaoApp? guardada;
    try {
      guardada = await ref.read(sessionStoreProvider).load();
    } catch (_) {
      return;
    }
    if (guardada == null || epoca != _epoca || state is! Autenticado) return;
    _definir(
      PrecisaTrocarSenha(
        guardada.deveTrocarSenha
            ? guardada
            : SessaoApp(
                accessToken: guardada.accessToken,
                accessTokenExpiraEm: guardada.accessTokenExpiraEm,
                refreshToken: guardada.refreshToken,
                refreshTokenExpiraEm: guardada.refreshTokenExpiraEm,
                deveTrocarSenha: true,
                contextoAtual: guardada.contextoAtual,
                contextosDisponiveis: guardada.contextosDisponiveis,
              ),
      ),
    );
  }

  /// `SESSAO_INVALIDA` sem o interceptor ter avisado: apaga e expira.
  Future<void> _encerrarPorExpiracao({
    String mensagem = mensagemSessaoExpirada,
  }) async {
    try {
      await ref.read(sessionStoreProvider).clear();
    } catch (_) {}
    _definir(NaoAutenticado(mensagem: mensagem));
    await _rodarGanchos();
  }

  /// Limpa o cache e avisa quem depende da sessão. Cada gancho é
  /// independente e idempotente; uma falha não impede o outro.
  Future<void> _rodarGanchos() async {
    if (!ref.mounted) return;
    final limpar = ref.read(limparCachesProvider);
    final encerrar = ref.read(aoEncerrarSessaoProvider);
    try {
      await limpar();
    } catch (_) {}
    try {
      await encerrar();
    } catch (_) {}
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
