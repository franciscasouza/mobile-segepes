import 'dart:async';

import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';

SessaoApp sessaoDeTeste({
  PerfilApp perfil = PerfilApp.aluno,
  bool deveTrocarSenha = false,
  List<ContextoApp> outros = const [],
}) {
  final atual = ContextoApp(
    instituicaoId: 1,
    nomeInstituicao: 'Escola Teste',
    perfil: perfil,
  );
  return SessaoApp(
    accessToken: 'access-teste',
    accessTokenExpiraEm: DateTime.utc(2030),
    refreshToken: 'refresh-teste',
    refreshTokenExpiraEm: DateTime.utc(2030),
    deveTrocarSenha: deveTrocarSenha,
    contextoAtual: atual,
    contextosDisponiveis: [atual, ...outros],
  );
}

/// Controlador falso: estado inicial fixo e ações registradas, sem rede nem
/// armazenamento.
class FakeAuthController extends AuthController {
  FakeAuthController(this.inicial);

  final AuthState inicial;
  int restaurarChamadas = 0;
  int sairChamadas = 0;
  final List<ContextoApp> contextosTrocados = [];

  /// Se definido, `restaurar` lança isto (depois de contar a chamada).
  Object? restaurarErro;

  /// Se definido, `trocarContexto` lança isto. Se [estadoNaFalhaDaTroca]
  /// também estiver definido, o estado muda para ele ANTES de lançar (modela
  /// o caminho fechado do controlador real: `NaoAutenticado(mensagem)` +
  /// `AppException`). Sem ele, o estado continua `Autenticado` (falha da
  /// API, contexto anterior mantido).
  AppException? erroNaTroca;
  AuthState? estadoNaFalhaDaTroca;

  /// Se definido, `trocarContexto` e `sair` esperam por ele antes de
  /// terminar (para testar o estado "em andamento").
  Completer<void>? segurarAcao;

  /// Se definido, `sair` lança isto (depois de contar a chamada e esperar
  /// [segurarAcao]), sem mudar o estado.
  Object? erroNoSair;

  /// Chamadas de `entrar` (CPF só com dígitos, como a tela envia).
  final List<({String cpf, String senha})> entrarChamadas = [];

  /// Se definido, `entrar` lança isto. Se [estadoNaFalhaDoLogin] também
  /// estiver definido, o estado muda para ele ANTES de lançar (modela
  /// `credenciaisInvalidas`/`perfilNaoDisponivel` do controlador real:
  /// `NaoAutenticado(mensagem)` + `AppException`).
  AppException? erroNoLogin;
  AuthState? estadoNaFalhaDoLogin;

  /// Se definido, `entrar` e `trocarSenha` esperam por ele antes de
  /// terminar (para testar o estado "enviando").
  Completer<void>? segurar;

  final List<({String atual, String nova, String confirmar})>
  trocarSenhaChamadas = [];
  AppException? erroNaTrocaDeSenha;

  @override
  AuthState build() => inicial;

  @override
  Future<void> entrar({required String cpf, required String senha}) async {
    entrarChamadas.add((cpf: cpf, senha: senha));
    await segurar?.future;
    final erro = erroNoLogin;
    if (erro != null) {
      final novo = estadoNaFalhaDoLogin;
      if (novo != null) state = novo;
      throw erro;
    }
  }

  @override
  Future<void> trocarSenha({
    required String senhaAtual,
    required String novaSenha,
    required String confirmar,
  }) async {
    trocarSenhaChamadas.add((
      atual: senhaAtual,
      nova: novaSenha,
      confirmar: confirmar,
    ));
    await segurar?.future;
    final erro = erroNaTrocaDeSenha;
    if (erro != null) throw erro;
  }

  void definir(AuthState novo) => state = novo;

  @override
  Future<void> restaurar() async {
    restaurarChamadas++;
    final erro = restaurarErro;
    if (erro != null) throw erro;
  }

  @override
  Future<void> sair() async {
    sairChamadas++;
    await segurarAcao?.future;
    final erro = erroNoSair;
    if (erro != null) throw erro;
    state = const NaoAutenticado();
  }

  @override
  Future<void> trocarContexto(ContextoApp contexto) async {
    contextosTrocados.add(contexto);
    await segurarAcao?.future;
    final erro = erroNaTroca;
    if (erro != null) {
      final novo = estadoNaFalhaDaTroca;
      if (novo != null) state = novo;
      throw erro;
    }
  }
}
