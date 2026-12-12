import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/notificacao.dart';
import 'package:segepes_app/data/repositories/notificacoes_repository.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/notificacoes/notificacoes_page.dart';
import 'package:segepes_app/features/shell/aluno_shell.dart';

import 'fake_aluno_repository.dart';
import 'fake_auth_controller.dart';

/// Repositório de notificações falso: cada operação delega a um callback que
/// o teste troca; as chamadas ficam registradas.
class FakeNotificacoesRepository extends Fake
    implements NotificacoesRepository {
  Future<NotificacoesPagina> Function(int? antesDeId) aoListar = (_) async =>
      const NotificacoesPagina(itens: []);
  Future<int> Function() aoContar = () async => 0;
  Future<void> Function(int id) aoMarcarLida = (_) async {};
  Future<void> Function() aoMarcarTodas = () async {};

  /// `antesDeId` de cada listagem, na ordem.
  final List<int?> listarChamadas = [];

  /// `quantidade` de cada listagem, na ordem.
  final List<int> quantidades = [];
  int contagemChamadas = 0;
  final List<int> marcadasLidas = [];
  int marcarTodasChamadas = 0;

  @override
  Future<NotificacoesPagina> listar({int? antesDeId, int quantidade = 30}) {
    listarChamadas.add(antesDeId);
    quantidades.add(quantidade);
    return aoListar(antesDeId);
  }

  @override
  Future<int> contagemNaoLidas() {
    contagemChamadas++;
    return aoContar();
  }

  @override
  Future<void> marcarLida(int id) {
    marcadasLidas.add(id);
    return aoMarcarLida(id);
  }

  @override
  Future<void> marcarTodasLidas() {
    marcarTodasChamadas++;
    return aoMarcarTodas();
  }
}

/// Notificação de teste (valores fictícios).
Notificacao notif(
  int id, {
  String? titulo,
  String? mensagem,
  String data = '2026-12-11T21:30:00',
  bool lida = false,
  String tipo = 'Info',
  int? entidadeId,
  String? entidadeTipo,
}) => Notificacao.fromJson({
  'id': id,
  'titulo': titulo ?? 'Titulo $id',
  'mensagem': mensagem ?? 'Mensagem $id',
  'data': data,
  'lida': lida,
  'tipo': tipo,
  'entidadeRelacionadaId': entidadeId,
  'entidadeRelacionadaTipo': entidadeTipo,
});

NotificacoesPagina pagina(List<Notificacao> itens, {int? proximo}) =>
    NotificacoesPagina(itens: itens, proximoAntesDeId: proximo);

AppException erroApp(
  AppErrorCode code, [
  String message = 'Mensagem do app.',
]) => AppException(code: code, message: message);

Page<void> _pagina(Widget filho) => NoTransitionPage<void>(child: filho);

final _raiz = GlobalKey<NavigatorState>(debugLabel: 'raiz-teste');

/// Roteador de teste com a mesma forma do real: casca (`AlunoShell`) com os
/// ramos do boletim e das solicitações (o detalhe vai para o navegador raiz)
/// e a rota `/notificacoes` FORA da casca.
GoRouter roteadorDeNotificacoes(String inicial) {
  final router = GoRouter(
    navigatorKey: _raiz,
    initialLocation: inicial,
    routes: [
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
                path: '/aluno/boletim',
                pageBuilder: (_, _) => _pagina(const Text('tela do boletim')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/aluno/frequencia',
                pageBuilder: (_, _) => _pagina(const Text('tela frequencia')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/aluno/horario',
                pageBuilder: (_, _) => _pagina(const Text('tela horario')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/aluno/solicitacoes',
                pageBuilder: (_, _) =>
                    _pagina(const Text('lista de solicitacoes')),
                routes: [
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: _raiz,
                    pageBuilder: (_, state) => _pagina(
                      Scaffold(
                        appBar: AppBar(title: const Text('Detalhe')),
                        body: Text(
                          'detalhe da solicitacao ${state.pathParameters['id']}',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/notificacoes',
        pageBuilder: (_, _) => _pagina(const NotificacoesPage()),
      ),
    ],
  );
  addTearDown(router.dispose);
  return router;
}

/// Abre a tela de notificações (ou a casca, em [inicial]) com os repositórios
/// falsos e um aluno autenticado.
Future<
  ({ProviderContainer container, GoRouter router, FakeAuthController auth})
>
abrirNotificacoes(
  WidgetTester tester,
  FakeNotificacoesRepository repo, {
  String inicial = '/notificacoes',
  bool assentar = true,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
  final container = ProviderContainer(
    overrides: [
      notificacoesRepositoryProvider.overrideWithValue(repo),
      alunoRepositoryProvider.overrideWithValue(FakeAlunoRepository()),
      authControllerProvider.overrideWith(() => auth),
    ],
  );
  addTearDown(container.dispose);
  final router = roteadorDeNotificacoes(inicial);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  if (assentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return (container: container, router: router, auth: auth);
}

/// Caminho da tela do topo da pilha (inclui o que foi empilhado com `push`).
String rotaDoTopo(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation;
