import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/format/formatters.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/data/models/solicitacao.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacao_detalhe_page.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacoes_providers.dart';

import '../../support/fake_aluno_repository.dart';
import '../../support/solicitacoes_harness.dart';

const _rota = '/aluno/solicitacoes/9001';

FakeAlunoRepository _com(SolicitacaoDetalhe d) =>
    FakeAlunoRepository()..aoBuscarSolicitacao = (_) async => d;

Finder get _baixar => find.widgetWithText(FilledButton, 'Baixar documento');
Finder get _campoMensagem => find.byKey(const ValueKey('campo-mensagem'));
Finder get _enviarMensagem =>
    find.widgetWithText(FilledButton, 'Enviar mensagem');
Finder get _cancelar =>
    find.widgetWithText(OutlinedButton, 'Cancelar solicitação');

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets(
    'mostra descrição, finalidade, resposta e previsão em hora local',
    (tester) async {
      await abrirSolicitacoes(tester, _com(detalhe()), inicial: _rota);

      expect(find.text('Declaração especial'), findsOneWidget);
      expect(find.textContaining('20261201-9001'), findsOneWidget);
      expect(find.text('Pronto'), findsOneWidget);
      expect(
        find.text('Declaração de matrícula para apresentar no estágio.'),
        findsOneWidget,
      );
      expect(find.text('Estágio'), findsOneWidget);
      expect(find.text('Documento disponível para download.'), findsOneWidget);
      // 2026-12-08T00:00:00-03:00 é o instante 03:00Z; exibido no fuso local.
      expect(
        find.text(formatarDataHora(DateTime.utc(2026, 12, 8, 3))),
        findsOneWidget,
      );
    },
  );

  testWidgets('campos opcionais ausentes não aparecem', (tester) async {
    final d = detalhe({
      'finalidade': null,
      'resposta': null,
      'previstaPara': null,
    });
    await abrirSolicitacoes(tester, _com(d), inicial: _rota);

    expect(find.text('Finalidade'), findsNothing);
    expect(find.text('Resposta da secretaria'), findsNothing);
    expect(find.text('Previsão'), findsNothing);
  });

  testWidgets('mensagens em ordem, com autor "Você"/"Secretaria"', (
    tester,
  ) async {
    final d = detalhe({
      'mensagens': [
        {
          'autor': 'Secretaria',
          'texto': 'Primeira.',
          'em': '2026-12-05T14:02:00-03:00',
        },
        {
          'autor': 'Você',
          'texto': 'Segunda.',
          'em': '2026-12-05T14:30:00-03:00',
        },
        {
          'autor': 'Fulano de Tal',
          'texto': 'Terceira.',
          'em': '2026-12-05T15:00:00-03:00',
        },
      ],
    });
    await abrirSolicitacoes(tester, _com(d), inicial: _rota);

    final textos = [
      for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? '',
    ];
    final i1 = textos.indexOf('Primeira.');
    final i2 = textos.indexOf('Segunda.');
    final i3 = textos.indexOf('Terceira.');
    expect(i1, greaterThan(-1));
    expect(i2, greaterThan(i1));
    expect(i3, greaterThan(i2));
    expect(find.text('Secretaria'), findsNWidgets(2));
    expect(find.text('Você'), findsOneWidget);
    // Nenhum nome vindo do servidor aparece.
    expect(find.text('Fulano de Tal'), findsNothing);
  });

  testWidgets('mensagens repetidas (mesmo autor, texto e hora) e atualização', (
    tester,
  ) async {
    Map<String, dynamic> m() => {
      'autor': 'Você',
      'texto': 'Igual.',
      'em': '2026-12-05T14:30:00-03:00',
    };
    var rodada = 0;
    final repo = FakeAlunoRepository()
      ..aoBuscarSolicitacao = (_) async {
        rodada++;
        return detalhe({
          'mensagens': [m(), m(), if (rodada > 1) m()],
        });
      };
    await abrirSolicitacoes(tester, repo, inicial: _rota);
    expect(find.text('Igual.'), findsNWidgets(2));

    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Igual.'), findsNWidgets(3));
  });

  group('mensagem', () {
    testWidgets('a caixa só existe com podeEnviarMensagem', (tester) async {
      await abrirSolicitacoes(
        tester,
        _com(detalhe({'podeEnviarMensagem': false})),
        inicial: _rota,
      );
      expect(_campoMensagem, findsNothing);
      expect(_enviarMensagem, findsNothing);
    });

    testWidgets('limite de 2000 com contador', (tester) async {
      await abrirSolicitacoes(tester, _com(detalhe()), inicial: _rota);
      expect(find.text('0/2000'), findsOneWidget);

      await tester.enterText(_campoMensagem, 'x' * 2001);
      await tester.pump();

      expect(find.text('2000/2000'), findsOneWidget);
      expect(
        tester.widget<TextField>(_campoMensagem).controller!.text.length,
        2000,
      );
    });

    testWidgets('vazia ou só espaços não envia', (tester) async {
      final repo = _com(detalhe());
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pump();
      await tester.enterText(_campoMensagem, '   ');
      await tester.tap(_enviarMensagem);
      await tester.pump();

      expect(repo.mensagensEnviadas, isEmpty);
      expect(find.text('Escreva uma mensagem.'), findsOneWidget);
    });

    testWidgets('enviar manda o texto aparado, limpa o campo e recarrega', (
      tester,
    ) async {
      final repo = _com(detalhe());
      await abrirSolicitacoes(tester, repo, inicial: _rota);
      expect(repo.detalheChamadas, [9001]);

      await tester.enterText(_campoMensagem, '  Olá, secretaria!  ');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pumpAndSettle();

      expect(repo.mensagensEnviadas, [(9001, 'Olá, secretaria!')]);
      expect(repo.detalheChamadas, [9001, 9001]);
      expect(tester.widget<TextField>(_campoMensagem).controller!.text, '');
    });

    testWidgets('duplo toque envia UMA mensagem', (tester) async {
      final c = Completer<void>();
      final repo = _com(detalhe())..aoEnviarMensagem = (_, _) async => c.future;
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.enterText(_campoMensagem, 'Oi');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pump();

      expect(repo.mensagensEnviadas, hasLength(1));
      expect(tester.widget<FilledButton>(_enviarMensagem).onPressed, isNull);
      c.complete();
      await tester.pumpAndSettle();
      expect(repo.mensagensEnviadas, hasLength(1));
    });

    testWidgets('erro de requisição: mostra a mensagem e mantém o texto', (
      tester,
    ) async {
      final repo = _com(detalhe())
        ..aoEnviarMensagem = (_, _) async => throw erroApp(
          AppErrorCode.requisicaoInvalida,
          'A solicitação está encerrada.',
        );
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.enterText(_campoMensagem, 'Meu texto');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pumpAndSettle();

      expect(find.text('A solicitação está encerrada.'), findsOneWidget);
      expect(
        tester.widget<TextField>(_campoMensagem).controller!.text,
        'Meu texto',
      );
      expect(repo.mensagensEnviadas, hasLength(1));
    });

    testWidgets('solicitação encerrada no meio: a caixa some, a mensagem do '
        'servidor continua visível', (tester) async {
      var encerrada = false;
      final repo = FakeAlunoRepository();
      repo.aoBuscarSolicitacao = (_) async => detalhe(
        encerrada
            ? {'podeEnviarMensagem': false, 'status': 'Cancelada'}
            : {'podeEnviarMensagem': true},
      );
      repo.aoEnviarMensagem = (_, _) async {
        encerrada = true;
        throw erroApp(
          AppErrorCode.requisicaoInvalida,
          'A solicitação está encerrada.',
        );
      };
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.enterText(_campoMensagem, 'Meu texto');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pumpAndSettle();

      expect(repo.detalheChamadas, [9001, 9001]);
      expect(_campoMensagem, findsNothing);
      expect(find.text('Cancelada'), findsOneWidget);
      expect(find.text('A solicitação está encerrada.'), findsOneWidget);
    });

    testWidgets('conversa longa: o erro de envio aparece junto da caixa, não '
        'perto do título "Mensagens"', (tester) async {
      final repo = FakeAlunoRepository();
      repo.aoBuscarSolicitacao = (_) async => detalhe({
        'mensagens': [
          for (var i = 0; i < 30; i++)
            {
              'autor': i.isEven ? 'Você' : 'Secretaria',
              'texto': 'Mensagem número $i.',
              'em': '2026-12-05T14:30:00-03:00',
            },
        ],
      });
      repo.aoEnviarMensagem = (_, _) async =>
          throw erroApp(AppErrorCode.offline);
      await abrirSolicitacoes(tester, repo, inicial: _rota);
      // Tela de celular: a caixa fica abaixo da dobra.
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      expect(_campoMensagem, findsNothing);

      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, -6000),
        4000,
      );
      await tester.pumpAndSettle();
      await tester.enterText(_campoMensagem, 'Meu texto');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pumpAndSettle();

      final aviso = find.text(
        'Sem conexão com a internet. Verifique sua rede e tente novamente.',
      );
      expect(aviso, findsOneWidget);
      // Visível na tela e logo acima da caixa; o título "Mensagens" ficou
      // para trás (fora da árvore montada).
      final altura = tester.view.physicalSize.height;
      final topoAviso = tester.getTopLeft(aviso).dy;
      final baseAviso = tester.getBottomLeft(aviso).dy;
      final topoCaixa = tester.getTopLeft(_campoMensagem).dy;
      expect(topoAviso, inInclusiveRange(0, altura));
      expect(topoCaixa, inInclusiveRange(0, altura));
      expect(topoCaixa - baseAviso, inInclusiveRange(0, 60));
      expect(find.text('Mensagens'), findsNothing);
    });

    testWidgets('sessão inválida: sem mensagem e sem repetir', (tester) async {
      final repo = _com(detalhe())
        ..aoEnviarMensagem = (_, _) async =>
            throw erroApp(AppErrorCode.sessaoInvalida, 'Sessão inválida.');
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.enterText(_campoMensagem, 'Oi');
      await tester.ensureVisible(_enviarMensagem);
      await tester.tap(_enviarMensagem);
      await tester.pumpAndSettle();

      expect(repo.mensagensEnviadas, hasLength(1));
      expect(find.text('Sessão inválida.'), findsNothing);
      expect(find.text('Sua sessão expirou. Entre novamente.'), findsNothing);
    });
  });

  group('cancelar', () {
    testWidgets('só aparece com podeCancelar', (tester) async {
      await abrirSolicitacoes(tester, _com(detalhe()), inicial: _rota);
      expect(_cancelar, findsNothing);
    });

    testWidgets('pede confirmação; "Não" não cancela', (tester) async {
      final repo = _com(detalhe({'podeCancelar': true, 'status': 'Pendente'}));
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.ensureVisible(_cancelar);
      await tester.tap(_cancelar);
      await tester.pumpAndSettle();
      expect(find.text('Cancelar esta solicitação?'), findsOneWidget);

      await tester.tap(find.text('Não'));
      await tester.pumpAndSettle();

      expect(repo.cancelamentos, isEmpty);
      expect(find.text('Cancelar esta solicitação?'), findsNothing);
    });

    testWidgets('confirmando, cancela, recarrega o detalhe e a lista', (
      tester,
    ) async {
      var cancelada = false;
      final repo = FakeAlunoRepository();
      repo.aoBuscarSolicitacoes = () async => [resumo(9001)];
      repo.aoBuscarSolicitacao = (_) async => detalhe(
        cancelada
            ? {'podeCancelar': false, 'status': 'Cancelada'}
            : {'podeCancelar': true, 'status': 'Pendente'},
      );
      repo.aoCancelar = (_) async {
        cancelada = true;
      };
      final h = await abrirSolicitacoes(tester, repo);
      await tester.tap(find.textContaining('20261201-9001'));
      await tester.pumpAndSettle();
      expect(repo.detalheChamadas, [9001]);
      final listaAntes = repo.solicitacoesChamadas;

      await tester.ensureVisible(_cancelar);
      await tester.tap(_cancelar);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sim, cancelar'));
      await tester.pumpAndSettle();

      expect(repo.cancelamentos, [9001]);
      expect(repo.detalheChamadas, [9001, 9001]);
      expect(_cancelar, findsNothing);
      expect(find.text('Cancelada'), findsOneWidget);
      expect(rotaAtual(h.router), _rota);

      // A lista foi invalidada: ao reaparecer, busca de novo.
      h.router.pop();
      await tester.pumpAndSettle();
      expect(repo.solicitacoesChamadas, greaterThan(listaAntes));
      expect(
        find.text('Cancelada'),
        findsNothing,
      ); // veio do servidor: Pendente
    });

    testWidgets('erro ao cancelar mostra a mensagem do servidor', (
      tester,
    ) async {
      final repo = _com(detalhe({'podeCancelar': true}))
        ..aoCancelar = (_) async => throw erroApp(
          AppErrorCode.requisicaoInvalida,
          'Só é possível cancelar solicitações pendentes.',
        );
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      await tester.ensureVisible(_cancelar);
      await tester.tap(_cancelar);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sim, cancelar'));
      await tester.pumpAndSettle();

      expect(
        find.text('Só é possível cancelar solicitações pendentes.'),
        findsOneWidget,
      );
      expect(repo.cancelamentos, hasLength(1));
    });
  });

  group('download', () {
    testWidgets('sem arquivo não oferece "Baixar documento"', (tester) async {
      await abrirSolicitacoes(
        tester,
        _com(detalhe({'temArquivo': false, 'status': 'EmAnalise'})),
        inicial: _rota,
      );
      expect(find.text('Baixar documento'), findsNothing);
    });

    testWidgets('baixa com indicador de progresso e abre o arquivo', (
      tester,
    ) async {
      final c = Completer<File>();
      final repo = _com(detalhe())..aoBaixar = (_) => c.future;
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<FilledButton>(_baixar).onPressed, isNull);

      final arquivo = File('/tmp/solicitacao_teste_a.pdf');
      c.complete(arquivo);
      await tester.pumpAndSettle();

      expect(repo.baixarChamadas, [9001]);
      expect(abridor.abertos, [arquivo]);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // O caminho do arquivo nunca aparece na tela.
      expect(find.textContaining('/tmp'), findsNothing);
      expect(find.textContaining('.pdf'), findsNothing);
    });

    testWidgets('duplo toque baixa UMA vez', (tester) async {
      final c = Completer<File>();
      final repo = _com(detalhe())..aoBaixar = (_) => c.future;
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.tap(_baixar);
      await tester.pump();
      c.complete(File('/tmp/a.pdf'));
      await tester.pumpAndSettle();

      expect(repo.baixarChamadas, hasLength(1));
      expect(abridor.abertos, hasLength(1));
    });

    testWidgets('baixar de novo SEMPRE pergunta ao servidor', (tester) async {
      var n = 0;
      final repo = _com(detalhe())
        ..aoBaixar = (_) async => File('/tmp/versao_${++n}.pdf');
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pumpAndSettle();
      await tester.tap(_baixar);
      await tester.pumpAndSettle();

      expect(repo.baixarChamadas, [9001, 9001]);
      expect(
        [for (final f in abridor.abertos) f.path],
        ['/tmp/versao_1.pdf', '/tmp/versao_2.pdf'],
      );
    });

    testWidgets('naoEncontrado: "Documento indisponível no momento."', (
      tester,
    ) async {
      final repo = _com(detalhe())
        ..aoBaixar = (_) async => throw erroApp(AppErrorCode.naoEncontrado);
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pumpAndSettle();

      expect(find.text('Documento indisponível no momento.'), findsOneWidget);
      expect(find.text('Este item não existe mais.'), findsNothing);
      expect(abridor.abertos, isEmpty);
    });

    testWidgets('erroInterno: "Tentar novamente" repete só ao tocar', (
      tester,
    ) async {
      var falhar = true;
      final repo = _com(detalhe())
        ..aoBaixar = (_) async {
          if (falhar) throw erroApp(AppErrorCode.erroInterno);
          return File('/tmp/ok.pdf');
        };
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pumpAndSettle();

      expect(find.text('Tentar novamente'), findsOneWidget);
      expect(repo.baixarChamadas, hasLength(1));

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(repo.baixarChamadas, hasLength(2));
      expect(abridor.abertos, hasLength(1));
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.text('Baixar documento'), findsOneWidget);
    });

    testWidgets('abridor que falha: "Não foi possível abrir o documento '
        'neste aparelho."', (tester) async {
      final repo = _com(detalhe());
      final abridor = FakeAbridorDeArquivo()
        ..erro = const ArquivoNaoAbertoException();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pumpAndSettle();

      expect(
        find.text('Não foi possível abrir o documento neste aparelho.'),
        findsOneWidget,
      );
    });

    testWidgets('tela fechada no meio do download: não abre o arquivo', (
      tester,
    ) async {
      final c = Completer<File>();
      final repo = _com(detalhe())..aoBaixar = (_) => c.future;
      final abridor = FakeAbridorDeArquivo();
      final h = await abrirSolicitacoes(
        tester,
        repo,
        inicial: _rota,
        abridor: abridor,
      );

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pump();
      h.router.go('/aluno/solicitacoes');
      await tester.pumpAndSettle();
      expect(find.byType(SolicitacaoDetalhePage), findsNothing);

      c.complete(File('/tmp/a.pdf'));
      await tester.pumpAndSettle();

      expect(abridor.abertos, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelado (logout no meio): sem mensagem de erro', (
      tester,
    ) async {
      final repo = _com(detalhe())
        ..aoBaixar = (_) async => throw erroApp(AppErrorCode.cancelado);
      final abridor = FakeAbridorDeArquivo();
      await abrirSolicitacoes(tester, repo, inicial: _rota, abridor: abridor);

      await tester.ensureVisible(_baixar);
      await tester.tap(_baixar);
      await tester.pumpAndSettle();

      expect(find.text('Operação cancelada.'), findsNothing);
      expect(abridor.abertos, isEmpty);
    });
  });

  group('carregamento', () {
    testWidgets('404: "não existe mais", sem "Tentar novamente"', (
      tester,
    ) async {
      final repo = FakeAlunoRepository()
        ..aoBuscarSolicitacao = (_) async =>
            throw erroApp(AppErrorCode.naoEncontrado);
      await abrirSolicitacoes(tester, repo, inicial: _rota);

      expect(find.text('Este item não existe mais.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('offline: ErrorView com "Tentar novamente"', (tester) async {
      var falhar = true;
      final repo = FakeAlunoRepository()
        ..aoBuscarSolicitacao = (_) async {
          if (falhar) throw erroApp(AppErrorCode.offline);
          return detalhe();
        };
      await abrirSolicitacoes(tester, repo, inicial: _rota);
      expect(find.byType(ErrorView), findsOneWidget);

      falhar = false;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Declaração especial'), findsOneWidget);
    });

    testWidgets('id ilegível na rota não chama a API', (tester) async {
      final repo = FakeAlunoRepository();
      await abrirSolicitacoes(tester, repo, inicial: '/aluno/solicitacoes/abc');
      expect(repo.detalheChamadas, isEmpty);
      expect(find.text('Este item não existe mais.'), findsOneWidget);
    });

    testWidgets('voltar em link direto (sem tela anterior) vai à lista', (
      tester,
    ) async {
      final h = await abrirSolicitacoes(
        tester,
        _com(detalhe()),
        inicial: _rota,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(rotaAtual(h.router), '/aluno/solicitacoes');
    });
  });
}
