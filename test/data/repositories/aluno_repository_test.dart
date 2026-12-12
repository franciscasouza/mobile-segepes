import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/aluno_api.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/models/solicitacao.dart';
import 'package:segepes_app/data/repositories/aluno_repository.dart';
import 'package:segepes_app/data/repositories/solicitacao_arquivo_store.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_secure_store.dart';

const _base = 'https://api.exemplo.test/api/app/v1';

Map<String, Object?> _contexto() => {
  'instituicaoId': 7,
  'nomeInstituicao': 'Escola X',
  'perfil': 'Aluno',
};

Object? _fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync());

Map<String, Object?> _envelope(Object? data) => {'success': true, 'data': data};

Map<String, Object?> _erro(String code, String message) => {
  'success': false,
  'code': code,
  'message': message,
};

const _turma = {
  'alunoTurmaId': 1201,
  'nomeTurma': 'Turma Exemplo A',
  'curso': 'Curso Exemplo',
  'periodoLetivo': '2026/2',
  'situacao': 'Cursando',
  'ativa': true,
};

class _Ambiente {
  _Ambiente(this.adapter, this.repo, this.cache, this.arquivos, this.temp);

  final FakeHttpAdapter adapter;
  final AlunoRepository repo;
  final InMemoryCacheStore cache;
  final SolicitacaoArquivoStore arquivos;
  final Directory temp;
}

Future<_Ambiente> _criar(
  Map<String, List<FakeResponse>> rotas, {
  Future<void> Function(RequestOptions)? aguardar,
}) async {
  final adapter = FakeHttpAdapter(rotas, onFetch: aguardar);
  final sessions = SessionStore(InMemorySecureStore());
  await sessions.save(
    SessaoApp.fromJson({
      'accessToken': 'access-1',
      'accessTokenExpiraEm': '2026-12-12T03:15:00Z',
      'refreshToken': 'refresh-1',
      'refreshTokenExpiraEm': '2027-01-11T03:00:00Z',
      'deveTrocarSenha': false,
      'contextoAtual': _contexto(),
      'contextosDisponiveis': [_contexto()],
    }),
  );
  final dio = buildAuthedDio(
    baseUrl: _base,
    sessions: sessions,
    refresh: (_, _) async => throw StateError('sem refresh neste teste'),
    onSessionExpired: () {},
    adapter: adapter,
    delay: (_) async {},
  );
  final temp = await Directory.systemTemp.createTemp('segepes_repo_test_');
  addTearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });
  final cache = InMemoryCacheStore(agora: () => DateTime.utc(2026, 3, 1, 10));
  final arquivos = SolicitacaoArquivoStore(temporario: () async => temp);
  final repo = AlunoRepository(
    api: AlunoApi(dio),
    cache: cache,
    arquivos: arquivos,
    agora: () => DateTime.utc(2026, 3, 5, 12),
  );
  return _Ambiente(adapter, repo, cache, arquivos, temp);
}

Future<AppException> _falha(Future<Object?> f) async {
  try {
    await f;
  } on AppException catch (e) {
    return e;
  }
  fail('esperava AppException');
}

void main() {
  group('cache de leitura', () {
    test(
      'boletim_desembrulha_data_e_grava_no_cache_com_a_chave_correta',
      () async {
        final a = await _criar({
          'GET aluno/boletim': [
            FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
          ],
        });

        final r = await a.repo.boletim();

        expect(r.antigo, isFalse);
        expect(r.data.alunoTurmaId, 1201);
        expect(r.data.nomeTurma, 'Turma Exemplo A');
        final entrada = await a.cache.read('aluno:boletim:default');
        expect(entrada, isNotNull);
        expect(jsonDecode(entrada!.json), _fixture('boletim.json'));
      },
    );

    test('chaves de cache de cada leitura (com e sem alunoTurmaId)', () async {
      final a = await _criar({
        'GET aluno/turmas': [
          FakeResponse.json(200, _envelope([_turma])),
        ],
        'GET aluno/frequencia': [
          FakeResponse.json(200, _envelope(_frequencia())),
        ],
        'GET aluno/horario': [
          FakeResponse.json(200, _envelope(<Object?>[])),
          FakeResponse.json(200, _envelope(<Object?>[])),
        ],
        'GET aluno/disciplinas/5001/conteudos': [
          FakeResponse.json(200, _envelope(<Object?>[])),
          FakeResponse.json(200, _envelope(<Object?>[])),
        ],
        'GET aluno/carteirinha': [
          FakeResponse.json(200, _envelope(_fixture('carteirinha.json'))),
        ],
      });

      await a.repo.turmas();
      await a.repo.frequencia();
      await a.repo.horario();
      await a.repo.horario(alunoTurmaId: 12);
      await a.repo.conteudos(5001);
      await a.repo.conteudos(5001, alunoTurmaId: 12);
      await a.repo.carteirinha();

      for (final chave in [
        'aluno:turmas',
        'aluno:frequencia:default',
        'aluno:horario:default',
        'aluno:horario:12',
        'aluno:conteudos:5001:default',
        'aluno:conteudos:5001:12',
        'aluno:carteirinha:default',
      ]) {
        expect(await a.cache.read(chave), isNotNull, reason: chave);
      }
    });

    test('boletim_sem_alunoTurmaId_nao_envia_o_parametro', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
        ],
      });
      await a.repo.boletim();
      final req = a.adapter.requestsFor('GET aluno/boletim').single;
      expect(req.uri.queryParameters, isEmpty);
      expect(req.uri.hasQuery, isFalse);
    });

    test('com alunoTurmaId: 12 a query é ?alunoTurmaId=12', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
        ],
      });
      await a.repo.boletim(alunoTurmaId: 12);
      final req = a.adapter.requestsFor('GET aluno/boletim').single;
      expect(req.uri.query, 'alunoTurmaId=12');
      expect(await a.cache.read('aluno:boletim:12'), isNotNull);
      expect(await a.cache.read('aluno:boletim:default'), isNull);
    });

    test('boletim_offline_serve_cache_antigo', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
          const FakeResponse.transportFailure(),
        ],
      });
      await a.repo.boletim();

      final r = await a.repo.boletim();

      expect(r.antigo, isTrue);
      expect(r.fetchedAt, DateTime.utc(2026, 3, 5, 12));
      expect(r.data.alunoTurmaId, 1201);
    });

    test('boletim 500 e 503 MANUTENCAO servem o cache antigo', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
          FakeResponse.json(500, _erro('ERRO_INTERNO', 'x')),
          FakeResponse.json(503, _erro('MANUTENCAO', '')),
        ],
      });
      await a.repo.boletim();
      expect((await a.repo.boletim()).antigo, isTrue);
      expect((await a.repo.boletim()).antigo, isTrue);
    });

    test('boletim_404_nao_serve_cache', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
          FakeResponse.json(404, _erro('NAO_ENCONTRADO', 'Recurso')),
        ],
      });
      await a.repo.boletim();

      final e = await _falha(a.repo.boletim());

      expect(e.code, AppErrorCode.naoEncontrado);
    });

    test('400 não serve cache e vira requisicaoInvalida', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
          FakeResponse.json(
            400,
            _erro('REQUISICAO_INVALIDA', 'Parâmetro alunoTurmaId inválido.'),
          ),
        ],
      });
      await a.repo.boletim();
      final e = await _falha(a.repo.boletim());
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.message, 'Parâmetro alunoTurmaId inválido.');
    });

    test('offline sem cache lança offline', () async {
      final a = await _criar({
        'GET aluno/boletim': [const FakeResponse.transportFailure()],
      });
      expect((await _falha(a.repo.boletim())).code, AppErrorCode.offline);
    });

    test('resposta 200 malformada vira erro de resposta inválida', () async {
      final a = await _criar({
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope({'alunoTurmaId': 'x'})),
          FakeResponse.json(200, _envelope(<Object?>[])),
          FakeResponse.text(200, '<html>oops</html>', contentType: 'text/html'),
        ],
      });
      for (var i = 0; i < 3; i++) {
        final e = await _falha(a.repo.boletim());
        expect(e.code, AppErrorCode.erroInterno, reason: 'caso $i');
      }
      expect(await a.cache.read('aluno:boletim:default'), isNull);
    });

    test(
      'lista com item malformado (TypeError) vira erro, não crash',
      () async {
        final a = await _criar({
          'GET aluno/turmas': [
            FakeResponse.json(200, _envelope(['não é mapa'])),
          ],
        });
        expect((await _falha(a.repo.turmas())).code, AppErrorCode.erroInterno);
      },
    );

    test('conteudos_usa_o_caminho_disciplinas/{id}/conteudos', () async {
      final a = await _criar({
        'GET aluno/disciplinas/5001/conteudos': [
          FakeResponse.json(
            200,
            _envelope([
              {'data': '2026-03-02', 'conteudo': null, 'presenca': 'Presente'},
            ]),
          ),
        ],
      });
      final r = await a.repo.conteudos(5001, alunoTurmaId: 12);
      expect(r.data, hasLength(1));
      final req = a.adapter
          .requestsFor('GET aluno/disciplinas/5001/conteudos')
          .single;
      expect(req.uri.path, endsWith('/aluno/disciplinas/5001/conteudos'));
      expect(req.uri.query, 'alunoTurmaId=12');
    });
  });

  group('carteirinha', () {
    test('carteirinha_nao_e_chamada_por_outros_metodos', () async {
      final a = await _criar({
        'GET aluno/turmas': [
          FakeResponse.json(200, _envelope([_turma])),
        ],
        'GET aluno/boletim': [
          FakeResponse.json(200, _envelope(_fixture('boletim.json'))),
        ],
        'GET aluno/frequencia': [
          FakeResponse.json(200, _envelope(_frequencia())),
        ],
        'GET aluno/horario': [FakeResponse.json(200, _envelope(<Object?>[]))],
        'GET aluno/disciplinas/5001/conteudos': [
          FakeResponse.json(200, _envelope(<Object?>[])),
        ],
        'GET aluno/solicitacoes/tipos': [
          FakeResponse.json(200, _envelope(<Object?>[])),
        ],
        'GET aluno/solicitacoes': [
          FakeResponse.json(200, _envelope(<Object?>[])),
        ],
        'GET aluno/foto': [
          FakeResponse.text(200, 'JPG', contentType: 'image/jpeg'),
        ],
        'GET aluno/carteirinha': [
          FakeResponse.json(200, _envelope(_fixture('carteirinha.json'))),
        ],
      });

      await a.repo.turmas();
      await a.repo.boletim();
      await a.repo.frequencia();
      await a.repo.horario();
      await a.repo.conteudos(5001);
      await a.repo.tiposDocumento();
      await a.repo.solicitacoes();
      await a.repo.foto();

      expect(a.adapter.calls('GET aluno/carteirinha'), 0);
      expect(
        a.adapter.requests.where((r) => r.uri.path.contains('carteirinha')),
        isEmpty,
      );

      final c = await a.repo.carteirinha();
      expect(c.data.nome, 'Aluno Exemplo');
      expect(a.adapter.calls('GET aluno/carteirinha'), 1);
    });

    test('carteirinha offline serve o cache; 404 não', () async {
      final a = await _criar({
        'GET aluno/carteirinha': [
          FakeResponse.json(200, _envelope(_fixture('carteirinha.json'))),
          const FakeResponse.transportFailure(),
          FakeResponse.json(404, _erro('NAO_ENCONTRADO', 'x')),
        ],
      });
      await a.repo.carteirinha();
      expect((await a.repo.carteirinha()).antigo, isTrue);
      expect(
        (await _falha(a.repo.carteirinha())).code,
        AppErrorCode.naoEncontrado,
      );
    });
  });

  group('sem cache de dados', () {
    test('solicitacoes_nao_usam_cache (offline lança offline)', () async {
      final a = await _criar({
        'GET aluno/solicitacoes': [
          FakeResponse.json(
            200,
            _envelope([
              {
                'id': 9001,
                'protocolo': '20261201-9001',
                'tipo': 'Outros',
                'status': 'Pendente',
                'criadaEm': '2026-12-01T10:15:00-03:00',
                'atualizadaEm': null,
              },
            ]),
          ),
          const FakeResponse.transportFailure(),
        ],
      });
      final lista = await a.repo.solicitacoes();
      expect(lista.single.id, 9001);

      final e = await _falha(a.repo.solicitacoes());
      expect(e.code, AppErrorCode.offline);
      expect(await a.cache.read('aluno:solicitacoes'), isNull);
    });

    test('solicitacao(id) lê o detalhe', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001': [
          FakeResponse.json(
            200,
            _envelope(_fixture('solicitacao_detalhe.json')),
          ),
        ],
      });
      final d = await a.repo.solicitacao(9001);
      expect(d.id, 9001);
      expect(d.temArquivo, isTrue);
    });

    test('tiposDocumento lê a lista', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/tipos': [
          FakeResponse.json(
            200,
            _envelope([
              {
                'id': 3,
                'nome': 'Declaração',
                'descricao': null,
                'exigeAnexoAluno': false,
                'prazoDiasPadrao': 5,
              },
            ]),
          ),
        ],
      });
      final t = await a.repo.tiposDocumento();
      expect(t.single.id, 3);
    });

    test('foto_devolve_bytes', () async {
      final a = await _criar({
        'GET aluno/foto': [
          FakeResponse.text(200, 'JPEGBYTES', contentType: 'image/jpeg'),
        ],
      });
      final b = await a.repo.foto();
      expect(b, isA<Uint8List>());
      expect(utf8.decode(b), 'JPEGBYTES');
      expect(await a.cache.read('aluno:foto'), isNull);
    });

    test(
      'foto 404 lança naoEncontrado; corpo vazio lança resposta inválida',
      () async {
        final a = await _criar({
          'GET aluno/foto': [
            FakeResponse.json(404, _erro('NAO_ENCONTRADO', 'x')),
            FakeResponse.text(200, '', contentType: 'image/jpeg'),
          ],
        });
        expect((await _falha(a.repo.foto())).code, AppErrorCode.naoEncontrado);
        expect((await _falha(a.repo.foto())).code, AppErrorCode.erroInterno);
      },
    );
  });

  group('solicitações com efeito', () {
    test('criarSolicitacao_envia_json_sem_campos_nulos_e_le_201', () async {
      final a = await _criar({
        'POST aluno/solicitacoes': [
          FakeResponse.json(
            201,
            _envelope({
              'id': 9002,
              'protocolo': '20261212-9002',
              'tipo': 'Outros',
              'status': 'Pendente',
              'criadaEm': '2026-12-12T10:15:00-03:00',
              'atualizadaEm': null,
            }),
          ),
        ],
      });

      final r = await a.repo.criarSolicitacao(
        const NovaSolicitacao(tipo: 'Outros', descricao: 'Preciso de ...'),
      );

      expect(r.id, 9002);
      expect(r.status, 'Pendente');
      final req = a.adapter.requestsFor('POST aluno/solicitacoes').single;
      expect(req.data, {'tipo': 'Outros', 'descricao': 'Preciso de ...'});
    });

    test('criarSolicitacao 400 mostra a mensagem do servidor', () async {
      final a = await _criar({
        'POST aluno/solicitacoes': [
          FakeResponse.json(
            400,
            _erro('REQUISICAO_INVALIDA', 'Tipo da solicitação inválido.'),
          ),
        ],
      });
      final e = await _falha(
        a.repo.criarSolicitacao(const NovaSolicitacao(descricao: 'x')),
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.message, 'Tipo da solicitação inválido.');
    });

    test('enviarMensagem aceita 204 e envia {mensagem}', () async {
      final a = await _criar({
        'POST aluno/solicitacoes/9001/mensagens': [FakeResponse.text(204, '')],
      });
      await a.repo.enviarMensagem(9001, 'Obrigado!');
      final req = a.adapter
          .requestsFor('POST aluno/solicitacoes/9001/mensagens')
          .single;
      expect(req.data, {'mensagem': 'Obrigado!'});
    });

    test('cancelarSolicitacao aceita 204', () async {
      final a = await _criar({
        'POST aluno/solicitacoes/9001/cancelar': [FakeResponse.text(204, '')],
      });
      await a.repo.cancelarSolicitacao(9001);
      final req = a.adapter
          .requestsFor('POST aluno/solicitacoes/9001/cancelar')
          .single;
      expect(req.data, isNull);
    });

    test('cancelarSolicitacao 400 mapeia para requisicaoInvalida com a '
        'mensagem do servidor', () async {
      final a = await _criar({
        'POST aluno/solicitacoes/9001/cancelar': [
          FakeResponse.json(
            400,
            _erro(
              'REQUISICAO_INVALIDA',
              'Apenas solicitações pendentes podem ser canceladas.',
            ),
          ),
        ],
      });
      final e = await _falha(a.repo.cancelarSolicitacao(9001));
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.message, 'Apenas solicitações pendentes podem ser canceladas.');
    });

    test('ações com efeito não são repetidas em falha de transporte', () async {
      final a = await _criar({
        'POST aluno/solicitacoes/9001/cancelar': [
          const FakeResponse.transportFailure(),
        ],
      });
      expect(
        (await _falha(a.repo.cancelarSolicitacao(9001))).code,
        AppErrorCode.offline,
      );
      expect(a.adapter.calls('POST aluno/solicitacoes/9001/cancelar'), 1);
    });
  });

  group('baixarArquivo', () {
    test('baixarArquivo_grava_pdf_no_store_e_devolve_o_File', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.text(
            200,
            '%PDF-1.4 conteudo',
            contentType: 'application/pdf',
          ),
        ],
      });

      final f = await a.repo.baixarArquivo(9001);

      expect(f.path, endsWith('solicitacoes/solicitacao_9001.pdf'));
      expect(utf8.decode(await f.readAsBytes()), '%PDF-1.4 conteudo');
      expect(f.path, startsWith(a.temp.path));
    });

    test('baixar de novo sobrescreve o arquivo', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.text(200, '%PDF-1 a', contentType: 'application/pdf'),
          FakeResponse.text(200, '%PDF-1 b', contentType: 'application/pdf'),
        ],
      });
      await a.repo.baixarArquivo(9001);
      final f = await a.repo.baixarArquivo(9001);
      expect(utf8.decode(await f.readAsBytes()), '%PDF-1 b');
    });

    test('baixarArquivo_404_lanca_naoEncontrado', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.json(404, _erro('NAO_ENCONTRADO', 'x')),
        ],
      });
      final e = await _falha(a.repo.baixarArquivo(9001));
      expect(e.code, AppErrorCode.naoEncontrado);
      expect(
        File('${a.temp.path}/solicitacoes/solicitacao_9001.pdf').existsSync(),
        isFalse,
      );
    });

    test('baixarArquivo_500_lanca_erroInterno', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.json(500, _erro('ERRO_INTERNO', 'x')),
        ],
      });
      final e = await _falha(a.repo.baixarArquivo(9001));
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.podeUsarCache, isTrue); // a tela oferece "tentar de novo"
    });

    test('200 com corpo vazio lança resposta inválida e não grava', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.text(200, '', contentType: 'application/pdf'),
        ],
      });
      final e = await _falha(a.repo.baixarArquivo(9001));
      expect(e.code, AppErrorCode.erroInterno);
      expect(
        File('${a.temp.path}/solicitacoes/solicitacao_9001.pdf').existsSync(),
        isFalse,
      );
    });

    test('200 que não é PDF (portal cativo em HTML) não é gravado', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          FakeResponse.text(
            200,
            '<html>entre no wifi</html>',
            contentType: 'text/html',
          ),
          FakeResponse.text(
            200,
            'PDF-sem-o-magic',
            contentType: 'application/pdf',
          ),
        ],
      });
      for (var i = 0; i < 2; i++) {
        final e = await _falha(a.repo.baixarArquivo(9001));
        expect(e.code, AppErrorCode.erroInterno, reason: 'caso $i');
      }
      expect(
        File('${a.temp.path}/solicitacoes/solicitacao_9001.pdf').existsSync(),
        isFalse,
      );
      expect(Directory('${a.temp.path}/solicitacoes').existsSync(), isFalse);
    });

    test(
      'erro JSON que chega como bytes mantém a mensagem do servidor',
      () async {
        final a = await _criar({
          'GET aluno/solicitacoes/9001/arquivo': [
            FakeResponse.json(
              400,
              _erro('REQUISICAO_INVALIDA', 'Arquivo ainda não liberado.'),
            ),
            FakeResponse.json(503, _erro('MANUTENCAO', 'Voltamos às 10h.')),
          ],
          'GET aluno/foto': [
            FakeResponse.json(
              400,
              _erro('REQUISICAO_INVALIDA', 'Foto indisponível.'),
            ),
          ],
        });
        final e1 = await _falha(a.repo.baixarArquivo(9001));
        expect(e1.code, AppErrorCode.requisicaoInvalida);
        expect(e1.message, 'Arquivo ainda não liberado.');
        final e2 = await _falha(a.repo.baixarArquivo(9001));
        expect(e2.code, AppErrorCode.manutencao);
        expect(e2.message, 'Voltamos às 10h.');
        final e3 = await _falha(a.repo.foto());
        expect(e3.message, 'Foto indisponível.');
      },
    );

    test('offline lança offline', () async {
      final a = await _criar({
        'GET aluno/solicitacoes/9001/arquivo': [
          const FakeResponse.transportFailure(),
        ],
      });
      expect(
        (await _falha(a.repo.baixarArquivo(9001))).code,
        AppErrorCode.offline,
      );
    });

    test(
      'limpar durante o download: não grava e lança sessão encerrada',
      () async {
        final liberar = Completer<void>();
        final chegou = Completer<void>();
        final a = await _criar(
          {
            'GET aluno/solicitacoes/9001/arquivo': [
              FakeResponse.text(
                200,
                '%PDF-1.4 conteudo',
                contentType: 'application/pdf',
              ),
            ],
          },
          aguardar: (o) async {
            chegou.complete();
            await liberar.future;
          },
        );

        final download = a.repo.baixarArquivo(9001);
        final resultado = _falha(download);
        await chegou.future;
        await a.arquivos.limpar(); // logout / troca de contexto
        liberar.complete();

        final e = await resultado;
        expect(e.code, AppErrorCode.cancelado);
        expect(
          File('${a.temp.path}/solicitacoes/solicitacao_9001.pdf').existsSync(),
          isFalse,
        );
        expect(Directory('${a.temp.path}/solicitacoes').existsSync(), isFalse);
      },
    );
  });
}

Map<String, Object?> _frequencia() => {
  'alunoTurmaId': 1201,
  'frequenciaGeral': 90.0,
  'frequenciaMinimaAprovacao': 75.0,
  'geradoEm': '2026-12-12T13:20:00+00:00',
  'disciplinas': <Object?>[],
};
