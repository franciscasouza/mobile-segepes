import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/features/aluno/boletim/boletim_providers.dart';
import 'package:segepes_app/features/aluno/solicitacoes/nova_solicitacao_page.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacoes_providers.dart';

import '../../support/fake_aluno_repository.dart';
import '../../support/solicitacoes_harness.dart';

const _aviso = 'Este documento pode exigir anexo; entregue-o na secretaria.';

FakeAlunoRepository _repo() {
  final repo = FakeAlunoRepository();
  repo.aoBuscarTipos = () async => [
    tipoDoc(3, 'Declaração de matrícula'),
    tipoDoc(4, 'Histórico escolar', exigeAnexo: true),
  ];
  repo.aoCriarSolicitacao = (_) async => resumo(9100, protocolo: '20261212-1');
  repo.aoBuscarSolicitacao = (id) async =>
      detalhe({'id': id, 'status': 'Pendente', 'temArquivo': false});
  return repo;
}

Finder get _descricao => find.byKey(const ValueKey('campo-descricao'));
Finder get _finalidade => find.byKey(const ValueKey('campo-finalidade'));
Finder get _enviar => find.widgetWithText(FilledButton, 'Enviar solicitação');

Future<void> _abrirNova(WidgetTester tester, FakeAlunoRepository repo) async {
  final h = await abrirSolicitacoes(tester, repo);
  await tester.tap(find.text('Nova solicitação'));
  await tester.pumpAndSettle();
  expect(rotaAtual(h.router), '/aluno/solicitacoes/nova');
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('carrega os tipos do catálogo', (tester) async {
    final repo = _repo();
    await _abrirNova(tester, repo);

    expect(repo.tiposChamadas, 1);
    expect(find.text('Declaração de matrícula'), findsOneWidget);
    expect(find.text('Histórico escolar'), findsOneWidget);
    expect(find.byType(NovaSolicitacaoPage), findsOneWidget);
  });

  testWidgets('tipo que exige anexo mostra o aviso e continua selecionável', (
    tester,
  ) async {
    final repo = _repo();
    await _abrirNova(tester, repo);

    expect(find.text(_aviso), findsOneWidget);

    await tester.tap(find.text('Histórico escolar'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Preciso do histórico.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(repo.criarChamadas, hasLength(1));
    expect(repo.criarChamadas.single['tipoDocumentoSolicitacaoId'], 4);
  });

  testWidgets('descrição vazia (ou só espaços) bloqueia no cliente', (
    tester,
  ) async {
    final repo = _repo();
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();
    expect(find.text('Descreva o que você precisa.'), findsOneWidget);

    await tester.enterText(_descricao, '   \n  ');
    await tester.tap(_enviar);
    await tester.pumpAndSettle();
    expect(find.text('Descreva o que você precisa.'), findsOneWidget);
    expect(repo.criarChamadas, isEmpty);
  });

  testWidgets('sem tipo escolhido bloqueia no cliente', (tester) async {
    final repo = _repo();
    await _abrirNova(tester, repo);
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(find.text('Escolha o tipo de documento.'), findsOneWidget);
    expect(repo.criarChamadas, isEmpty);
  });

  testWidgets('contadores e limites: descrição 1000, finalidade 500', (
    tester,
  ) async {
    await _abrirNova(tester, _repo());

    expect(find.text('0/1000'), findsOneWidget);
    expect(find.text('0/500'), findsOneWidget);

    await tester.enterText(_descricao, 'a' * 1001);
    await tester.enterText(_finalidade, 'b' * 501);
    await tester.pump();

    expect(find.text('1000/1000'), findsOneWidget);
    expect(find.text('500/500'), findsOneWidget);
    expect(tester.widget<TextField>(_descricao).controller!.text.length, 1000);
    expect(tester.widget<TextField>(_finalidade).controller!.text.length, 500);
  });

  testWidgets('o corpo enviado omite nulos e apara os textos', (tester) async {
    final repo = _repo();
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, '  Preciso para o estágio.  ');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(repo.criarChamadas.single, {
      'descricao': 'Preciso para o estágio.',
      'alunoTurmaId': 1201,
      'tipoDocumentoSolicitacaoId': 3,
    });
  });

  testWidgets('com finalidade, ela segue no corpo', (tester) async {
    final repo = _repo();
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.enterText(_finalidade, 'Estágio');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(repo.criarChamadas.single, {
      'descricao': 'Texto.',
      'finalidade': 'Estágio',
      'alunoTurmaId': 1201,
      'tipoDocumentoSolicitacaoId': 3,
    });
  });

  testWidgets('sem catálogo: exige o tipo legado, com rótulos', (tester) async {
    final repo = _repo()..aoBuscarTipos = () async => [];
    await _abrirNova(tester, repo);

    for (final r in [
      'Segunda via de declaração',
      'Histórico escolar oficial',
      'Declaração especial',
      'Atestado de conclusão',
      'Transferência',
      'Trancamento de matrícula',
      'Revisão de nota',
      'Justificativa de falta',
      'Outros',
    ]) {
      expect(find.text(r), findsOneWidget, reason: r);
    }

    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();
    expect(find.text('Escolha o tipo de documento.'), findsOneWidget);
    expect(repo.criarChamadas, isEmpty);

    await tester.tap(find.text('Revisão de nota'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(repo.criarChamadas.single, {
      'tipo': 'RevisaoNota',
      'descricao': 'Texto.',
      'alunoTurmaId': 1201,
    });
  });

  testWidgets('catálogo com falha: ErrorView com "Tentar novamente", sem lista '
      'legada; repetir recarrega', (tester) async {
    var falhar = true;
    final repo = _repo()
      ..aoBuscarTipos = () async {
        if (falhar) throw erroApp(AppErrorCode.erroInterno);
        return [tipoDoc(3, 'Declaração de matrícula')];
      };
    await _abrirNova(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(find.text('Outros'), findsNothing);
    expect(find.text('Transferência'), findsNothing);
    expect(_enviar, findsNothing);

    falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(repo.tiposChamadas, 2);
    expect(find.byType(ErrorView), findsNothing);
    expect(find.text('Declaração de matrícula'), findsOneWidget);
    expect(find.text('Outros'), findsNothing);
  });

  testWidgets('catálogo com sessão inválida não desenha nada', (tester) async {
    final repo = _repo()
      ..aoBuscarTipos = () async => throw erroApp(AppErrorCode.sessaoInvalida);
    await _abrirNova(tester, repo);

    expect(find.byType(ErrorView), findsOneWidget); // ErrorView silenciosa
    expect(find.text('Tentar novamente'), findsNothing);
    expect(find.text('Outros'), findsNothing);
    expect(_enviar, findsNothing);
  });

  testWidgets('catálogo carregado e nova busca falha: o formulário e o envio '
      'seguem coerentes (sem cair no legado)', (tester) async {
    var falhar = false;
    final repo = _repo()
      ..aoBuscarTipos = () async {
        if (falhar) throw erroApp(AppErrorCode.erroInterno);
        return [tipoDoc(3, 'Declaração de matrícula')];
      };
    final h = await abrirSolicitacoes(tester, repo);
    await tester.tap(find.text('Nova solicitação'));
    await tester.pumpAndSettle();
    expect(find.text('Declaração de matrícula'), findsOneWidget);

    falhar = true;
    h.container.invalidate(tiposDocumentoProvider);
    await tester.pumpAndSettle();

    // Mesmo catálogo na tela e na validação: nada de lista legada.
    expect(find.text('Declaração de matrícula'), findsOneWidget);
    expect(find.text('Outros'), findsNothing);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(find.text('Escolha o tipo de documento.'), findsNothing);
    expect(repo.criarChamadas.single['tipoDocumentoSolicitacaoId'], 3);
  });

  // Matrícula (alunoTurmaId): sem ele o servidor não gera a declaração.
  group('matrícula', () {
    Future<void> enviar(WidgetTester tester) async {
      await tester.tap(find.text('Declaração de matrícula'));
      await tester.pumpAndSettle();
      await tester.enterText(_descricao, 'Texto.');
      await tester.ensureVisible(_enviar);
      await tester.tap(_enviar);
      await tester.pumpAndSettle();
    }

    testWidgets('matrícula escolhida é enviada', (tester) async {
      final repo = _repo();
      final h = await abrirSolicitacoes(tester, repo);
      h.container.read(alunoTurmaSelecionadaProvider.notifier).state = 777;
      await tester.tap(find.text('Nova solicitação'));
      await tester.pumpAndSettle();
      await enviar(tester);

      expect(repo.criarChamadas.single['alunoTurmaId'], 777);
    });

    testWidgets('sem escolha, envia a matrícula marcada como ativa', (
      tester,
    ) async {
      final repo = FakeAlunoRepository(
        turmas: [
          turmaDeTeste(1100, ativa: false),
          turmaDeTeste(1201),
          turmaDeTeste(1300, ativa: false),
        ],
      );
      repo.aoBuscarTipos = () async => [tipoDoc(3, 'Declaração de matrícula')];
      repo.aoCriarSolicitacao = (_) async => resumo(9100);
      repo.aoBuscarSolicitacao = (id) async => detalhe({'id': id});
      await _abrirNova(tester, repo);
      await enviar(tester);

      expect(repo.criarChamadas.single['alunoTurmaId'], 1201);
    });

    testWidgets('matrículas indisponíveis: omite e a criação segue', (
      tester,
    ) async {
      final repo = _repo()
        ..aoBuscarTurmas = () async => throw erroApp(AppErrorCode.offline);
      await _abrirNova(tester, repo);
      await enviar(tester);

      expect(repo.criarChamadas, hasLength(1));
      expect(repo.criarChamadas.single.containsKey('alunoTurmaId'), isFalse);
      expect(repo.criarChamadas.single['tipoDocumentoSolicitacaoId'], 3);
    });

    testWidgets('nenhuma matrícula ativa (ou lista vazia): omite', (
      tester,
    ) async {
      final repo = FakeAlunoRepository(
        turmas: [turmaDeTeste(1100, ativa: false)],
      );
      repo.aoBuscarTipos = () async => [tipoDoc(3, 'Declaração de matrícula')];
      repo.aoCriarSolicitacao = (_) async => resumo(9100);
      repo.aoBuscarSolicitacao = (id) async => detalhe({'id': id});
      await _abrirNova(tester, repo);
      await enviar(tester);

      expect(repo.criarChamadas.single.containsKey('alunoTurmaId'), isFalse);
    });
  });

  testWidgets('Voltar do sistema durante o envio não sai; depois, segue ao '
      'detalhe', (tester) async {
    final c = Completer<void>();
    final repo = _repo()
      ..aoCriarSolicitacao = (_) async {
        await c.future;
        return resumo(9100);
      };
    final h = await abrirSolicitacoes(tester, repo);
    await tester.tap(find.text('Nova solicitação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pump();

    // Back do sistema e seta do AppBar: ambos ignorados com envio em curso.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(rotaAtual(h.router), '/aluno/solicitacoes/nova');
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(milliseconds: 500));
    expect(rotaAtual(h.router), '/aluno/solicitacoes/nova');
    expect(find.byType(NovaSolicitacaoPage), findsOneWidget);

    c.complete();
    await tester.pumpAndSettle();
    expect(rotaAtual(h.router), '/aluno/solicitacoes/9100');
    expect(repo.criarChamadas, hasLength(1));
  });

  testWidgets('sucesso: atualiza a lista e abre o detalhe no lugar do form', (
    tester,
  ) async {
    final repo = _repo();
    final h = await abrirSolicitacoes(tester, repo);
    expect(repo.solicitacoesChamadas, 1);
    await tester.tap(find.text('Nova solicitação'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(rotaAtual(h.router), '/aluno/solicitacoes/9100');
    expect(repo.detalheChamadas, [9100]);

    // Voltar não retorna ao formulário preenchido.
    h.router.pop();
    await tester.pumpAndSettle();
    expect(rotaAtual(h.router), '/aluno/solicitacoes');
    expect(find.byType(NovaSolicitacaoPage), findsNothing);
    // A lista foi invalidada: ao reaparecer, busca de novo (Riverpod pausa o
    // que está sob outra rota).
    expect(repo.solicitacoesChamadas, 2);
  });

  testWidgets('requisição inválida mostra a mensagem e mantém o formulário', (
    tester,
  ) async {
    final repo = _repo()
      ..aoCriarSolicitacao = (_) async => throw erroApp(
        AppErrorCode.requisicaoInvalida,
        'O tipo de documento selecionado não está disponível.',
      );
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Meu texto.');
    await tester.enterText(_finalidade, 'Minha finalidade');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(
      find.text('O tipo de documento selecionado não está disponível.'),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(_descricao).controller!.text, 'Meu texto.');
    expect(
      tester.widget<TextField>(_finalidade).controller!.text,
      'Minha finalidade',
    );
    expect(find.byType(NovaSolicitacaoPage), findsOneWidget);
    // Nunca repete sozinho.
    expect(repo.criarChamadas, hasLength(1));
  });

  testWidgets('falha transitória: mostra o erro e só repete se o usuário '
      'apertar de novo', (tester) async {
    var falhar = true;
    final repo = _repo()
      ..aoCriarSolicitacao = (_) async {
        if (falhar) throw erroApp(AppErrorCode.offline);
        return resumo(9100);
      };
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Meu texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Sem conexão com a internet. Verifique sua rede e tente novamente.',
      ),
      findsOneWidget,
    );
    expect(repo.criarChamadas, hasLength(1));
    expect(tester.widget<TextField>(_descricao).controller!.text, 'Meu texto.');

    falhar = false;
    await tester.tap(_enviar);
    await tester.pumpAndSettle();
    expect(repo.criarChamadas, hasLength(2));
  });

  testWidgets('duplo toque cria UMA solicitação e o botão fica desabilitado', (
    tester,
  ) async {
    final c = Completer<void>();
    final repo = _repo()
      ..aoCriarSolicitacao = (_) async {
        await c.future;
        return resumo(9100);
      };
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);

    // Dois toques antes de qualquer rebuild.
    await tester.tap(_enviar);
    await tester.tap(_enviar);
    await tester.pump();

    expect(repo.criarChamadas, hasLength(1));
    expect(tester.widget<FilledButton>(_enviar).onPressed, isNull);

    await tester.tap(_enviar, warnIfMissed: false);
    await tester.pump();
    expect(repo.criarChamadas, hasLength(1));

    c.complete();
    await tester.pumpAndSettle();
    expect(repo.criarChamadas, hasLength(1));
  });

  testWidgets('sessão inválida no envio: sem mensagem e sem repetir', (
    tester,
  ) async {
    final repo = _repo()
      ..aoCriarSolicitacao = (_) async =>
          throw erroApp(AppErrorCode.sessaoInvalida, 'Sessão inválida.');
    await _abrirNova(tester, repo);
    await tester.tap(find.text('Declaração de matrícula'));
    await tester.pumpAndSettle();
    await tester.enterText(_descricao, 'Texto.');
    await tester.ensureVisible(_enviar);
    await tester.tap(_enviar);
    await tester.pumpAndSettle();

    expect(repo.criarChamadas, hasLength(1));
    expect(find.text('Sessão inválida.'), findsNothing);
    expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
