import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/models/solicitacao.dart';
import 'package:segepes_app/features/aluno/solicitacoes/nova_solicitacao_page.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacao_detalhe_page.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacoes_page.dart';
import 'package:segepes_app/features/aluno/solicitacoes/solicitacoes_providers.dart';

import 'abrir_tela_aluno.dart';
import 'fake_aluno_repository.dart';

/// Abridor de PDF falso: só registra os arquivos (nunca chama o plugin).
class FakeAbridorDeArquivo implements AbridorDeArquivo {
  final List<File> abertos = [];

  /// Se definido, `abrir` lança isto (depois de registrar o arquivo).
  Object? erro;

  @override
  Future<void> abrir(File f) async {
    abertos.add(f);
    final e = erro;
    if (e != null) throw e;
  }
}

AppException erroApp(
  AppErrorCode code, [
  String message = 'Mensagem do app.',
]) => AppException(code: code, message: message);

SolicitacaoResumo resumo(
  int id, {
  String? protocolo,
  String tipo = 'Outros',
  String status = 'Pendente',
  String criadaEm = '2026-12-01T10:15:00-03:00',
}) => SolicitacaoResumo.fromJson({
  'id': id,
  'protocolo': protocolo ?? '20261201-$id',
  'tipo': tipo,
  'status': status,
  'criadaEm': criadaEm,
  'atualizadaEm': null,
});

/// Detalhe da fixture do guia, com campos trocados por [mudar].
SolicitacaoDetalhe detalhe([Map<String, dynamic> mudar = const {}]) =>
    SolicitacaoDetalhe.fromJson({
      ...fixtureJson('solicitacao_detalhe.json'),
      ...mudar,
    });

TipoDocumento tipoDoc(
  int id,
  String nome, {
  bool exigeAnexo = false,
  String? descricao,
}) => TipoDocumento.fromJson({
  'id': id,
  'nome': nome,
  'descricao': descricao,
  'exigeAnexoAluno': exigeAnexo,
  'prazoDiasPadrao': null,
});

/// Roteador mínimo com as rotas do app: a lista (dentro de uma "casca"
/// com `AppBar`), `nova` e `:id`.
Future<({ProviderContainer container, GoRouter router})> abrirSolicitacoes(
  WidgetTester tester,
  FakeAlunoRepository repo, {
  String inicial = '/aluno/solicitacoes',
  FakeAbridorDeArquivo? abridor,
  bool assentar = true,
}) async {
  // Tela alta: a lista é preguiçosa e as telas rolam; assim tudo é montado.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: inicial,
    routes: [
      GoRoute(
        path: '/aluno/solicitacoes',
        builder: (_, _) => Scaffold(
          appBar: AppBar(title: const Text('Casca')),
          body: const SolicitacoesPage(),
        ),
        routes: [
          GoRoute(path: 'nova', builder: (_, _) => const NovaSolicitacaoPage()),
          GoRoute(
            path: ':id',
            builder: (_, state) => SolicitacaoDetalhePage.daRota(state),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = await abrirTelaAluno(
    tester,
    repo,
    ProviderScope(
      overrides: [
        abridorDeArquivoProvider.overrideWithValue(
          abridor ?? FakeAbridorDeArquivo(),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
    assentar: assentar,
  );
  return (container: container, router: router);
}

/// Caminho da tela do topo da pilha (inclui o que foi empilhado com `push`).
String rotaAtual(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation;
