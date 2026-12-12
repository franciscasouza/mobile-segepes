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

  @override
  AuthState build() => inicial;

  void definir(AuthState novo) => state = novo;

  @override
  Future<void> restaurar() async => restaurarChamadas++;

  @override
  Future<void> sair() async {
    sairChamadas++;
    state = const NaoAutenticado();
  }

  @override
  Future<void> trocarContexto(ContextoApp contexto) async {
    contextosTrocados.add(contexto);
  }
}
