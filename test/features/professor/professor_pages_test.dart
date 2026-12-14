import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/professor/aula_avaliacao_pages.dart';
import 'package:segepes_app/features/professor/disciplina_page.dart';
import 'package:segepes_app/features/professor/hoje_page.dart';
import 'package:segepes_app/features/professor/professor_providers.dart';
import 'package:segepes_app/features/professor/envios_page.dart';
import 'package:segepes_app/features/professor/fila_providers.dart';
import 'package:segepes_app/features/professor/turmas_page.dart';
import 'package:segepes_app/data/api/professor_api.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/fila/motor_da_fila.dart';
import 'package:segepes_app/data/fila/operacao.dart';
import 'package:segepes_app/data/fila/relogio_captura.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_auth_controller.dart';
import '../../support/fake_professor_repository.dart';
import '../../support/fake_secure_store.dart';

/// API sem rede: todo envio cai como "sem conexão" (a fila guarda).
class _ApiSemRede extends Fake implements ProfessorApi {
  int envios = 0;

  @override
  Future<Object?> sync({
    required String instalacaoId,
    required List<Map<String, Object?>> operacoes,
  }) async {
    envios++;
    throw const AppException(code: AppErrorCode.offline, message: '');
  }
}

class _SemRelogio implements LeitorMonotonico {
  @override
  Future<LeituraMonotonica?> ler() async => null;
}

/// Abre [inicial] num roteador com as telas do professor e o repositório
/// falso. "Hoje" é 14/12/2026 (a aula 7002 do pacote de exemplo).
Future<({FakeProfessorRepository repo, GoRouter router})> _abrir(
  WidgetTester tester,
  String inicial, {
  FakeProfessorRepository? repo,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final r = repo ?? FakeProfessorRepository();
  final router = GoRouter(
    initialLocation: inicial,
    routes: [
      GoRoute(
        path: '/hoje',
        builder: (_, _) => const Scaffold(body: HojePage()),
      ),
      GoRoute(
        path: '/envios',
        builder: (_, _) => const Scaffold(body: EnviosPage()),
      ),
      GoRoute(
        path: '/turmas',
        builder: (_, _) => const Scaffold(body: TurmasPage()),
      ),
      GoRoute(
        path: '/professor/disciplinas/:id',
        builder: (_, s) => DisciplinaPage.daRota(s),
        routes: [
          GoRoute(path: 'aulas/:aulaId', builder: (_, s) => AulaPage.daRota(s)),
          GoRoute(
            path: 'avaliacoes/:avaliacaoId',
            builder: (_, s) => AvaliacaoPage.daRota(s),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  final banco = InMemoryCacheStore();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bancoDaFilaProvider.overrideWithValue(banco),
        relogioCapturaProvider.overrideWithValue(
          RelogioCaptura(armazenamento: banco, leitor: _SemRelogio()),
        ),
        sessionStoreProvider.overrideWithValue(
          SessionStore(InMemorySecureStore()),
        ),
        professorApiProvider.overrideWithValue(_ApiSemRede()),
        professorRepositoryProvider.overrideWithValue(r),
        hojeProvider.overrideWithValue(() => DateTime(2026, 12, 14, 9)),
        authControllerProvider.overrideWith(
          () => FakeAuthController(
            Autenticado(sessaoDeTeste(perfil: PerfilApp.professor)),
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (repo: r, router: router);
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('Turmas', () {
    testWidgets('lista as disciplinas com turma e bloqueio', (tester) async {
      await _abrir(tester, '/turmas');
      expect(find.text('Banco de Dados Exemplo'), findsOneWidget);
      expect(find.text('Redes Exemplo'), findsOneWidget);
      expect(find.textContaining('Turma Exemplo A'), findsOneWidget);
      expect(find.text('Pauta oficial congelada.'), findsOneWidget);
      expect(find.textContaining('Atualizado em'), findsOneWidget);
    });

    testWidgets('tocar abre o diário da disciplina', (tester) async {
      await _abrir(tester, '/turmas');
      await tester.tap(find.text('Banco de Dados Exemplo'));
      await tester.pumpAndSettle();
      expect(find.byType(DisciplinaPage), findsOneWidget);
      expect(find.text('Normalização, 3FN'), findsOneWidget);
    });

    testWidgets('sem disciplinas mostra o aviso', (tester) async {
      final repo = FakeProfessorRepository();
      final base = await repo.disciplinas();
      repo.aoBuscarDisciplinas = () async => base.copyComDisciplinas(const []);
      await _abrir(tester, '/turmas', repo: repo);
      expect(find.text('Nenhuma disciplina atribuída a você.'), findsOneWidget);
    });
  });

  group('Hoje', () {
    testWidgets('mostra a aula de hoje e a pendência de frequência', (
      tester,
    ) async {
      await _abrir(tester, '/hoje');
      // A aula 7002 (14/12) aparece uma vez por disciplina carregada com o
      // pacote de exemplo; as duas usam o mesmo pacote no repositório falso.
      expect(find.text('Pendente'), findsWidgets);
      expect(find.textContaining('novembro de 2026'), findsWidgets);
      expect(find.text('3 faltando'), findsWidgets);
    });

    testWidgets('pacote que falha não derruba as outras disciplinas', (
      tester,
    ) async {
      final repo = FakeProfessorRepository();
      final ok = repo.aoBuscarPacote;
      repo.aoBuscarPacote = (id) => id == 302
          ? Future.error(
              const AppException(code: AppErrorCode.offline, message: ''),
            )
          : ok(id);
      await _abrir(tester, '/hoje', repo: repo);
      expect(
        find.text('Não foi possível carregar 1 disciplina.'),
        findsOneWidget,
      );
      expect(find.text('Banco de Dados Exemplo'), findsWidgets);
    });
  });

  group('Diário da disciplina', () {
    testWidgets('mostra aulas (mais recente primeiro) e a pendência', (
      tester,
    ) async {
      await _abrir(tester, '/professor/disciplinas/301');
      expect(
        find.text('Chamada incompleta em meses anteriores'),
        findsOneWidget,
      );
      final recente = tester.getTopLeft(
        find.byKey(const ValueKey('aula-7002')),
      );
      final antiga = tester.getTopLeft(find.byKey(const ValueKey('aula-7001')));
      expect(recente.dy, lessThan(antiga.dy));
      expect(find.text('Normalização, 3FN'), findsOneWidget);
      expect(find.text('Sem conteúdo registrado'), findsOneWidget);
    });

    testWidgets('alunos mostram situação de saída e data de entrada', (
      tester,
    ) async {
      await _abrir(tester, '/professor/disciplinas/301');
      await tester.tap(find.byKey(const ValueKey('painel-alunos')));
      await tester.pumpAndSettle();
      expect(find.text('Transferido'), findsOneWidget);
      expect(find.text('Entrou em 10/09/2026'), findsOneWidget);
    });

    testWidgets('avaliações mostram pontos distribuídos', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301');
      await tester.tap(find.byKey(const ValueKey('painel-avaliacoes')));
      await tester.pumpAndSettle();
      expect(find.text('Pontos distribuídos: 30,0 de 100,0'), findsOneWidget);
      expect(find.text('AVA 1'), findsOneWidget);
    });

    testWidgets('resultados só são pedidos ao abrir o painel', (tester) async {
      final a = await _abrir(tester, '/professor/disciplinas/301');
      expect(a.repo.resultadosChamadas, 0);
      await tester.tap(find.byKey(const ValueKey('painel-resultados')));
      await tester.pumpAndSettle();
      expect(a.repo.resultadosChamadas, 1);
      expect(find.text('Recuperação'), findsOneWidget);
      // Sem nota: "—", nunca 0.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('resultado-9002')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
    });
  });

  group('Aula', () {
    testWidgets('mostra os slots e os não elegíveis apagados', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/7001');
      expect(find.text('Normalização, 3FN'), findsOneWidget);
      final um = find.byKey(const ValueKey('chamada-9001'));
      expect(find.descendant(of: um, matching: find.text('P')), findsOneWidget);
      expect(find.descendant(of: um, matching: find.text('F')), findsOneWidget);
      final dois = find.byKey(const ValueKey('chamada-9002'));
      expect(
        find.descendant(of: dois, matching: find.text('FJ')),
        findsOneWidget,
      );
      final tres = find.byKey(const ValueKey('chamada-9003'));
      expect(
        find.descendant(
          of: tres,
          matching: find.text('Não elegível nesta data'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('aula bloqueada mostra o motivo', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/7002');
      expect(find.text('Chamada bloqueada'), findsOneWidget);
      expect(
        find.text('Há mês anterior com chamada incompleta.'),
        findsOneWidget,
      );
    });

    testWidgets('aula que saiu do pacote avisa', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/9999');
      expect(find.text('Esta aula não está mais no pacote.'), findsOneWidget);
    });
  });

  group('Avaliação', () {
    testWidgets('nota lançada, sem nota como — e não elegível', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/avaliacoes/4001');
      expect(find.text('Nota de 0 a 30,0'), findsOneWidget);
      final um = find.byKey(const ValueKey('nota-9001'));
      expect(
        find.descendant(of: um, matching: find.text('24')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: um, matching: find.text('Entregou atrasado')),
        findsOneWidget,
      );
      final dois = find.byKey(const ValueKey('nota-9002'));
      expect(
        find.descendant(of: dois, matching: find.text('—')),
        findsOneWidget,
      );
      expect(find.descendant(of: dois, matching: find.text('0')), findsNothing);
      final tres = find.byKey(const ValueKey('nota-9003'));
      expect(
        find.descendant(of: tres, matching: find.text('Não elegível')),
        findsOneWidget,
      );
    });
  });

  group('Lançar pela fila', () {
    EstadoFila fila(WidgetTester t) =>
        ProviderScope.containerOf(t.element(find.byType(Scaffold).first))
            .read(filaProvider);

    testWidgets('marcar a chamada e salvar põe na fila', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/7001');
      // 9001 tinha [P, F]: tocar no segundo horário vira P.
      await tester.tap(find.byKey(const ValueKey('slot-9001-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('salvar-chamada')));
      await tester.pumpAndSettle();
      expect(
        find.text('Salvo no aparelho. Será enviado quando houver internet.'),
        findsOneWidget,
      );
      final op = fila(tester).operacoes.single;
      expect(op.tipo, TipoOperacao.chamada);
      final alunos = op.corpo['alunos'] as List;
      expect((alunos.first as Map)['slots'], ['p', 'p']);
      // Sem rede, continua na fila e a tela avisa.
      expect(find.text('Aguardando envio'), findsOneWidget);
    });

    testWidgets('"Todos presentes" mantém a falta justificada', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/7001');
      await tester.tap(find.byKey(const ValueKey('todos-presentes')));
      await tester.pump();
      final dois = find.byKey(const ValueKey('chamada-9002'));
      expect(
        find.descendant(of: dois, matching: find.text('FJ')),
        findsOneWidget,
      );
      expect(find.descendant(of: dois, matching: find.text('F')), findsNothing);
    });

    testWidgets('aula bloqueada não oferece salvar', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/aulas/7002');
      expect(find.text('Salvar chamada'), findsNothing);
      expect(find.byKey(const ValueKey('todos-presentes')), findsNothing);
    });

    testWidgets('lançar nota põe na fila e aparece em Envios', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/avaliacoes/4001');
      await tester.enterText(
        find.byKey(const ValueKey('campo-nota-9002')),
        '18',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('salvar-notas')));
      await tester.pumpAndSettle();
      final op = fila(tester).operacoes.single;
      expect(op.tipo, TipoOperacao.nota);
      expect((op.corpo['notas'] as List).single, containsPair('nota', 18));
    });

    testWidgets('nota acima do valor bloqueia o salvar', (tester) async {
      await _abrir(tester, '/professor/disciplinas/301/avaliacoes/4001');
      await tester.enterText(
        find.byKey(const ValueKey('campo-nota-9002')),
        '31',
      );
      await tester.pump();
      expect(find.text('De 0 a 30'), findsOneWidget);
      final botao = tester.widget<FilledButton>(
        find.byKey(const ValueKey('salvar-notas')),
      );
      expect(botao.onPressed, isNull);
    });

    testWidgets('Envios mostra a fila vazia', (tester) async {
      await _abrir(tester, '/envios');
      expect(find.text('Tudo enviado'), findsOneWidget);
      expect(find.text('Nada aguardando envio.'), findsOneWidget);
    });
  });
}
