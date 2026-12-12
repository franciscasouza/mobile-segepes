import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../../data/models/sessao.dart';

const mensagemSessaoExpirada = 'Sua sessão expirou. Entre novamente.';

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

  @override
  AuthState build() => const AuthCarregando();

  void _definir(AuthState novo) {
    if (!ref.mounted) return;
    _epoca++;
    state = novo;
  }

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

  /// Login. Em falha, relança a [AppException] (a tela mostra a `message` e
  /// mantém o CPF digitado).
  Future<void> entrar({required String cpf, required String senha}) async {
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
  /// estado.
  Future<void> trocarSenha({
    required String senhaAtual,
    required String novaSenha,
    required String confirmar,
  }) async {
    final epoca = _epoca;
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
    if (epoca != _epoca) return;
    try {
      await ref.read(sessionStoreProvider).save(sessao);
    } catch (_) {
      throw mapError();
    }
    _definir(_estadoDe(sessao));
  }

  /// Troca instituição/perfil. Nunca envia um perfil desconhecido. Em falha
  /// (por exemplo, perfil indisponível) relança e mantém o contexto anterior.
  Future<void> trocarContexto(ContextoApp contexto) async {
    if (contexto.perfil == PerfilApp.desconhecido) {
      throw const AppException(
        code: AppErrorCode.requisicaoInvalida,
        message: 'Este perfil não está disponível no app.',
      );
    }
    final epoca = _epoca;
    final SessaoApp sessao;
    try {
      sessao = await ref.read(meApiProvider).trocarContexto(contexto);
    } on AppException {
      rethrow;
    } catch (_) {
      throw mapError();
    }
    if (epoca != _epoca) return;
    try {
      // O conteúdo muda com o contexto: o cache some ANTES da nova sessão.
      await ref.read(limparCachesProvider)();
    } catch (_) {
      // A sessão nova não pode ser perdida: o servidor já a emitiu.
    }
    try {
      await ref.read(sessionStoreProvider).save(sessao);
    } catch (_) {
      throw mapError();
    }
    _definir(_estadoDe(sessao));
  }

  /// Sai. A limpeza local acontece sempre, mesmo que a chamada ao servidor
  /// falhe (sem rede, por exemplo).
  Future<void> sair() async {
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

  /// `SESSAO_INVALIDA` sem o interceptor ter avisado: apaga e expira.
  Future<void> _encerrarPorExpiracao() async {
    try {
      await ref.read(sessionStoreProvider).clear();
    } catch (_) {}
    _definir(const NaoAutenticado(mensagem: mensagemSessaoExpirada));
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
