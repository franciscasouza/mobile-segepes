import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/data/api/me_api.dart';
import 'package:segepes_app/data/models/dispositivo.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/repositories/notificacoes_repository.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/conta/conta_page.dart';
import 'package:segepes_app/features/conta/conta_providers.dart';

import 'fake_auth_controller.dart';

/// `MeApi` falsa: só `me()`, delegando a um callback que o teste troca.
class FakeMeApi extends Fake implements MeApi {
  FakeMeApi(this.aoBuscar);

  Future<MeApp> Function() aoBuscar;
  int chamadas = 0;

  @override
  Future<MeApp> me() {
    chamadas++;
    return aoBuscar();
  }
}

/// Repositório falso de dispositivos e preferências de push.
class FakeContaRepository extends Fake implements NotificacoesRepository {
  Future<List<Dispositivo>> Function() aoListarDispositivos = () async => [];
  Future<void> Function(int id) aoRevogar = (_) async {};
  Future<List<PreferenciaPush>> Function() aoListarPreferencias = () async =>
      [];
  Future<void> Function(String tipo, bool ativo) aoDefinir = (_, _) async {};

  int dispositivosChamadas = 0;
  int preferenciasChamadas = 0;
  final List<int> revogados = [];
  final List<({String tipo, bool ativo})> definidas = [];

  @override
  Future<List<Dispositivo>> dispositivos() {
    dispositivosChamadas++;
    return aoListarDispositivos();
  }

  @override
  Future<void> revogarDispositivo(int id) {
    revogados.add(id);
    return aoRevogar(id);
  }

  @override
  Future<List<PreferenciaPush>> preferencias() {
    preferenciasChamadas++;
    return aoListarPreferencias();
  }

  @override
  Future<void> definirPreferencia(String tipo, bool ativo) {
    definidas.add((tipo: tipo, ativo: ativo));
    return aoDefinir(tipo, ativo);
  }
}

ContextoApp contextoDe(
  int instituicaoId,
  String nome, [
  PerfilApp perfil = PerfilApp.aluno,
]) => ContextoApp(
  instituicaoId: instituicaoId,
  nomeInstituicao: nome,
  perfil: perfil,
);

/// `me` de teste (valores fictícios, CPF já mascarado como o servidor manda).
MeApp meDeTeste({
  String nome = 'Pessoa Teste',
  String cpfMascarado = '***.***.***-00',
  ContextoApp? atual,
  List<ContextoApp>? disponiveis,
}) {
  final a = atual ?? contextoDe(1, 'Escola Teste');
  return MeApp(
    nome: nome,
    cpfMascarado: cpfMascarado,
    contextoAtual: a,
    contextosDisponiveis: disponiveis ?? [a],
    deveTrocarSenha: false,
  );
}

Dispositivo dispositivo(
  int id, {
  String modelo = 'Modelo X',
  bool esteAparelho = false,
  String plataforma = 'Android',
  String versaoApp = '1.0.0',
  String? ultimoAcesso = '2026-12-10T12:00:00Z',
}) => Dispositivo.fromJson({
  'id': id,
  'plataforma': plataforma,
  'modelo': modelo,
  'versaoApp': versaoApp,
  'ultimoAcessoEm': ultimoAcesso,
  'ehEsteDispositivo': esteAparelho,
});

PreferenciaPush preferencia(String tipo, {bool ativo = true}) =>
    PreferenciaPush(tipo: tipo, ativo: ativo);

const tiposDePush = [
  'SolicitacaoAtualizada',
  'NotaLancada',
  'AvisoInstitucional',
];

List<PreferenciaPush> preferenciasPadrao() => [
  for (final t in tiposDePush) preferencia(t),
];

Page<void> _pagina(Widget filho) => NoTransitionPage<void>(child: filho);

typedef ContaAberta = ({
  ProviderContainer container,
  GoRouter router,
  FakeAuthController auth,
  FakeMeApi me,
  FakeContaRepository repo,
});

/// Abre a tela de conta (rota `/conta` FORA da casca) com um aluno
/// autenticado. Com [empilhar], parte do boletim e faz `push('/conta')`
/// (para testar o botão de voltar).
Future<ContaAberta> abrirConta(
  WidgetTester tester, {
  FakeMeApi? me,
  FakeContaRepository? repo,
  String versao = '9.8.7',
  bool empilhar = false,
  bool assentar = true,
}) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final meApi = me ?? FakeMeApi(() async => meDeTeste());
  final contaRepo = repo ?? FakeContaRepository();
  final auth = FakeAuthController(Autenticado(sessaoDeTeste()));
  final container = ProviderContainer(
    overrides: [
      meApiProvider.overrideWithValue(meApi),
      notificacoesRepositoryProvider.overrideWithValue(contaRepo),
      authControllerProvider.overrideWith(() => auth),
      versaoAppProvider.overrideWith((_) async => versao),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: empilhar ? '/aluno/boletim' : '/conta',
    routes: [
      GoRoute(
        path: '/aluno/boletim',
        pageBuilder: (_, _) =>
            _pagina(const Scaffold(body: Text('tela do boletim'))),
      ),
      GoRoute(
        path: '/conta',
        pageBuilder: (_, _) => _pagina(const ContaPage()),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  if (empilhar) {
    await tester.pumpAndSettle();
    router.push<Object?>('/conta');
  }
  if (assentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return (
    container: container,
    router: router,
    auth: auth,
    me: meApi,
    repo: contaRepo,
  );
}
