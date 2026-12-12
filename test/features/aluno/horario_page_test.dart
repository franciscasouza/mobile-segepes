import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';
import 'package:segepes_app/data/models/aluno_horario.dart';
import 'package:segepes_app/features/aluno/horario/horario_page.dart';
import 'package:segepes_app/features/aluno/horario/horario_providers.dart';

import '../../support/abrir_tela_aluno.dart';
import '../../support/fake_aluno_repository.dart';

HorarioItem _h(
  int dia,
  String hora,
  String disciplina, {
  String nomeDoServidor = 'Texto do servidor',
}) => HorarioItem(
  diaSemana: dia,
  diaSemanaNome: nomeDoServidor,
  hora: hora,
  nomeDisciplina: disciplina,
);

Future<ProviderContainer> _abrir(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  bool assentar = true,
}) => abrirTelaAluno(
  tester,
  repo,
  cascaDeAba(const HorarioPage()),
  assentar: assentar,
);

FakeAlunoRepository _com(List<HorarioItem> itens) =>
    FakeAlunoRepository()..aoBuscarHorario = (_) async => carregado(itens);

double _y(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('agrupa por dia com os nomes do app e mostra hora e disciplina', (
    tester,
  ) async {
    await _abrir(tester, FakeAlunoRepository());

    expect(find.text('Segunda-feira'), findsOneWidget);
    expect(find.text('Quarta-feira'), findsOneWidget);
    expect(find.text('Sexta-feira'), findsOneWidget);
    expect(find.text('Terça-feira'), findsNothing);
    expect(find.text('Matemática Exemplo'), findsOneWidget);
    expect(find.text('Português Exemplo'), findsOneWidget);
    expect(find.text('20:40'), findsOneWidget);
    // Um cabeçalho por dia, com as aulas dele embaixo.
    final segunda = find.byKey(const ValueKey('dia-1'));
    expect(
      find.descendant(of: segunda, matching: find.text('Matemática Exemplo')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: segunda, matching: find.text('Artes Exemplo')),
      findsNothing,
    );
  });

  testWidgets('o nome do dia vem do NÚMERO, não do diaSemanaNome', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([
        _h(0, '08:00', 'A', nomeDoServidor: 'Segunda-Feira'),
        _h(6, '08:00', 'B', nomeDoServidor: 'Domingo'),
      ]),
    );

    expect(find.text('Domingo'), findsOneWidget);
    expect(find.text('Sábado'), findsOneWidget);
    expect(find.text('Segunda-Feira'), findsNothing);
    expect(find.text('Segunda-feira'), findsNothing);
  });

  testWidgets('dias em ordem 0..6 mesmo que o servidor mande fora de ordem', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([_h(6, '08:00', 'B'), _h(3, '08:00', 'C'), _h(0, '08:00', 'A')]),
    );

    final domingo = _y(tester, find.text('Domingo'));
    final quarta = _y(tester, find.text('Quarta-feira'));
    final sabado = _y(tester, find.text('Sábado'));
    expect(domingo, lessThan(quarta));
    expect(quarta, lessThan(sabado));
  });

  testWidgets('ordena por hora dentro do dia (9:30 antes de 10:00)', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([
        _h(1, '20:40', 'Terceira'),
        _h(1, '10:00', 'Segunda'),
        _h(1, '9:30', 'Primeira'),
      ]),
    );

    final a = _y(tester, find.text('Primeira'));
    final b = _y(tester, find.text('Segunda'));
    final c = _y(tester, find.text('Terceira'));
    expect(a, lessThan(b));
    expect(b, lessThan(c));
  });

  testWidgets('a hora é mostrada como veio (horário de parede, sem fuso)', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([_h(1, '23:30', 'Noite'), _h(2, '00:15', 'Cedo')]),
    );

    expect(find.text('23:30'), findsOneWidget);
    expect(find.text('00:15'), findsOneWidget);
  });

  testWidgets('horas iguais mantêm a ordem do servidor', (tester) async {
    await _abrir(
      tester,
      _com([_h(1, '19:00', 'Primeira'), _h(1, '19:00', 'Segunda')]),
    );

    expect(
      _y(tester, find.text('Primeira')),
      lessThan(_y(tester, find.text('Segunda'))),
    );
  });

  testWidgets('hora ilegível vai para o fim do dia, sem quebrar', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([_h(1, '', 'Sem hora'), _h(1, '08:00', 'Com hora')]),
    );

    expect(tester.takeException(), isNull);
    expect(
      _y(tester, find.text('Com hora')),
      lessThan(_y(tester, find.text('Sem hora'))),
    );
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('diaSemana fora de 0..6 não quebra e fica depois dos demais', (
    tester,
  ) async {
    await _abrir(
      tester,
      _com([_h(9, '08:00', 'Estranha'), _h(2, '08:00', 'Boa')]),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Estranha'), findsOneWidget);
    expect(
      _y(tester, find.text('Boa')),
      lessThan(_y(tester, find.text('Estranha'))),
    );
  });

  testWidgets('lista vazia mostra "Nenhum horário cadastrado."', (
    tester,
  ) async {
    await _abrir(tester, _com(const []));

    expect(find.text('Nenhum horário cadastrado.'), findsOneWidget);
    expect(find.byType(ErrorView), findsNothing);
  });

  testWidgets(
    'dado novo não mostra o aviso; dado antigo mostra com o fetchedAt',
    (tester) async {
      await _abrir(tester, FakeAlunoRepository());
      expect(find.byType(OfflineBadge), findsNothing);
    },
  );

  testWidgets('dado antigo mostra o OfflineBadge com o fetchedAt original', (
    tester,
  ) async {
    final gravado = DateTime.utc(2026, 12, 10, 8, 5);
    final repo = FakeAlunoRepository()
      ..aoBuscarHorario = (_) async =>
          carregado([_h(1, '08:00', 'A')], antigo: true, em: gravado);
    await _abrir(tester, repo);

    expect(
      tester.widget<OfflineBadge>(find.byType(OfflineBadge)).fetchedAt,
      gravado,
    );
  });

  testWidgets('enquanto carrega mostra o LoadingView', (tester) async {
    final espera = Completer<Loaded<List<HorarioItem>>>();
    final repo = FakeAlunoRepository()..aoBuscarHorario = (_) => espera.future;
    await _abrir(tester, repo, assentar: false);

    expect(find.byType(LoadingView), findsOneWidget);
    espera.complete(carregado([_h(1, '08:00', 'A')]));
    await tester.pumpAndSettle();
    expect(find.byType(LoadingView), findsNothing);
    expect(find.text('A'), findsOneWidget);
  });

  testWidgets('naoEncontrado mostra o ErrorView, sem tentar de novo', (
    tester,
  ) async {
    final repo = FakeAlunoRepository()
      ..aoBuscarHorario = (_) async => throw const AppException(
        code: AppErrorCode.naoEncontrado,
        message: 'Recurso não encontrado.',
        statusCode: 404,
      );
    await _abrir(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(repo.horarioChamadas, hasLength(1));
  });

  testWidgets('erro transitório oferece tentar de novo e refaz a busca', (
    tester,
  ) async {
    var falhar = true;
    final repo = FakeAlunoRepository()
      ..aoBuscarHorario = (_) async {
        if (falhar) {
          throw const AppException(code: AppErrorCode.offline, message: '');
        }
        return carregado([_h(1, '08:00', 'Aula Exemplo')]);
      };
    await _abrir(tester, repo);

    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorView), findsNothing);
    expect(find.text('Aula Exemplo'), findsOneWidget);
  });

  testWidgets('sem matrícula mostra o aviso e não pede o horário', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(turmas: const []);
    await _abrir(tester, repo);

    expect(find.text('Você ainda não possui matrícula.'), findsOneWidget);
    expect(find.text('Nenhum horário cadastrado.'), findsNothing);
    expect(repo.horarioChamadas, isEmpty);
  });

  testWidgets('trocar a matrícula refaz a busca com o alunoTurmaId', (
    tester,
  ) async {
    final repo = FakeAlunoRepository(
      turmas: [
        turmaDeTeste(1201),
        turmaDeTeste(1100, nome: 'Turma B'),
      ],
    );
    await _abrir(tester, repo);
    expect(repo.horarioChamadas, [null]);

    await tester.tap(find.byTooltip('Trocar matrícula'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('matricula-1100')));
    await tester.pumpAndSettle();

    expect(repo.horarioChamadas, [null, 1100]);
  });

  testWidgets('linhas idênticas (mesmo dia, hora e disciplina) sobrevivem a '
      'uma atualização', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var sufixo = '';
    final repo = FakeAlunoRepository()
      ..aoBuscarHorario = (_) async => carregado([
        _h(1, '19:00', 'Repetida$sufixo'),
        _h(1, '19:00', 'Repetida$sufixo'),
        _h(1, '19:00', 'Repetida$sufixo'),
        _h(3, '19:00', 'Outra$sufixo'),
      ]);
    final container = await _abrir(tester, repo);
    expect(find.text('Repetida'), findsNWidgets(3));

    sufixo = ' (nova)';
    container.invalidate(horarioProvider);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Repetida (nova)'), findsNWidgets(3));
    expect(find.text('Outra (nova)'), findsOneWidget);
  });

  testWidgets('puxar para atualizar refaz a busca', (tester) async {
    final repo = FakeAlunoRepository();
    await _abrir(tester, repo);
    expect(repo.horarioChamadas, hasLength(1));

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(repo.horarioChamadas, hasLength(2));
  });

  testWidgets('lista vazia também permite puxar para atualizar', (
    tester,
  ) async {
    final repo = _com(const []);
    await _abrir(tester, repo);

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(repo.horarioChamadas, hasLength(2));
  });
}
