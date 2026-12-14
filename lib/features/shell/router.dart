import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/splash_view.dart';
import '../../data/models/sessao.dart';
import '../auth/auth_controller.dart';
import '../auth/login_page.dart';
import '../auth/trocar_senha_page.dart';
import '../aluno/boletim/boletim_page.dart';
import '../aluno/carteirinha/carteirinha_page.dart';
import '../aluno/conteudos/conteudos_page.dart';
import '../aluno/frequencia/frequencia_page.dart';
import '../aluno/horario/horario_page.dart';
import '../aluno/solicitacoes/nova_solicitacao_page.dart';
import '../aluno/solicitacoes/solicitacao_detalhe_page.dart';
import '../aluno/solicitacoes/solicitacoes_page.dart';
import '../aluno/solicitacoes/solicitacoes_providers.dart'
    show rotaSolicitacoes;
import '../conta/conta_page.dart';
import '../notificacoes/notificacoes_page.dart';
import 'aluno_shell.dart';
import '../professor/aula_avaliacao_pages.dart';
import '../professor/disciplina_page.dart';
import '../professor/envios_page.dart';
import '../professor/hoje_page.dart';
import '../professor/professor_shell.dart';
import '../professor/turmas_page.dart';

const rotaCarregando = '/carregando';
const rotaLogin = '/login';
const rotaTrocarSenha = '/trocar-senha';
const rotaBoletim = '/aluno/boletim';
const rotaProfessor = '/professor';
const rotaTurmasProfessor = '/professor/turmas';
const rotaEnviosProfessor = '/professor/envios';
const _rotasComuns = {'/notificacoes', '/conta'};

/// Redirecionamento por estado de autenticação e perfil. Função pura: devolve
/// a rota de destino, ou `null` para ficar onde está.
String? redirecionar(AuthState estado, String local) {
  String? ir(String destino) => local == destino ? null : destino;

  return switch (estado) {
    AuthCarregando() => ir(rotaCarregando),
    NaoAutenticado() => ir(rotaLogin),
    // Bloqueia qualquer outra rota até a senha ser trocada.
    PrecisaTrocarSenha() => ir(rotaTrocarSenha),
    Autenticado(:final sessao) => switch (sessao.contextoAtual.perfil) {
      // Defensivo: o AuthController já não deixa chegar aqui (a mensagem do
      // login vem de `NaoAutenticado.mensagem`).
      PerfilApp.desconhecido => ir(rotaLogin),
      // O professor fica nas rotas dele e nas comuns (conta, notificações);
      // qualquer outra (login, aluno...) volta ao início dele.
      PerfilApp.professor =>
        local == rotaProfessor ||
                local.startsWith('$rotaProfessor/') ||
                _rotasComuns.contains(local)
            ? null
            : rotaProfessor,
      PerfilApp.aluno =>
        const {rotaLogin, rotaTrocarSenha, rotaCarregando}.contains(local) ||
                local == rotaProfessor
            ? rotaBoletim
            : null,
    },
  };
}

final _raizKey = GlobalKey<NavigatorState>(debugLabel: 'raiz');

/// Roteador do app. Reavalia o redirecionamento a cada mudança do
/// `AuthState`.
final routerProvider = Provider<GoRouter>((ref) {
  final mudou = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => mudou.value++);

  final router = GoRouter(
    navigatorKey: _raizKey,
    initialLocation: rotaCarregando,
    refreshListenable: mudou,
    redirect: (context, state) =>
        redirecionar(ref.read(authControllerProvider), state.matchedLocation),
    routes: [
      GoRoute(
        path: rotaCarregando,
        builder: (_, _) => const Scaffold(body: SplashView()),
      ),
      GoRoute(path: rotaLogin, builder: (_, _) => const LoginPage()),
      GoRoute(
        path: rotaTrocarSenha,
        builder: (_, _) => const TrocarSenhaPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AlunoShell(
          indiceAtual: shell.currentIndex,
          aoSelecionar: (i) =>
              shell.goBranch(i, initialLocation: i == shell.currentIndex),
          child: shell,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: rotaBoletim,
                builder: (_, _) => const BoletimPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/aluno/frequencia',
                builder: (_, _) => const FrequenciaPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/aluno/horario',
                builder: (_, _) => const HorarioPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: rotaSolicitacoes,
                builder: (_, _) => const SolicitacoesPage(),
                routes: [
                  // "nova" antes de ":id" para não ser lida como id.
                  GoRoute(
                    path: 'nova',
                    parentNavigatorKey: _raizKey,
                    builder: (_, _) => const NovaSolicitacaoPage(),
                  ),
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: _raizKey,
                    builder: (_, state) => SolicitacaoDetalhePage.daRota(state),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/aluno/disciplinas/:id/conteudos',
        builder: (_, state) => ConteudosPage.daRota(state),
      ),
      GoRoute(
        path: '/aluno/carteirinha',
        builder: (_, _) => const CarteirinhaPage(),
      ),
      GoRoute(
        path: '/notificacoes',
        builder: (_, _) => const NotificacoesPage(),
      ),
      GoRoute(path: '/conta', builder: (_, _) => const ContaPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => ProfessorShell(
          indiceAtual: shell.currentIndex,
          aoSelecionar: (i) =>
              shell.goBranch(i, initialLocation: i == shell.currentIndex),
          child: shell,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: rotaProfessor, builder: (_, _) => const HojePage()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: rotaTurmasProfessor,
                builder: (_, _) => const TurmasPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: rotaEnviosProfessor,
                builder: (_, _) => const EnviosPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/professor/disciplinas/:id',
        builder: (_, state) => DisciplinaPage.daRota(state),
        routes: [
          GoRoute(
            path: 'aulas/:aulaId',
            builder: (_, state) => AulaPage.daRota(state),
          ),
          GoRoute(
            path: 'avaliacoes/:avaliacaoId',
            builder: (_, state) => AvaliacaoPage.daRota(state),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    mudou.dispose();
  });
  return router;
});
