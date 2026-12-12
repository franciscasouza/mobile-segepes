import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/api/notificacoes_api.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/repositories/notificacoes_repository.dart';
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

Future<(NotificacoesRepository, FakeHttpAdapter)> _criar(
  Map<String, List<FakeResponse>> rotas,
) async {
  final adapter = FakeHttpAdapter(rotas);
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
  return (NotificacoesRepository(NotificacoesApi(dio)), adapter);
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
  test(
    'listar envia antesDeId e quantidade e repassa proximoAntesDeId',
    () async {
      final (repo, adapter) = await _criar({
        'GET notificacoes': [
          FakeResponse.json(200, _envelope(_fixture('notificacoes.json'))),
        ],
      });

      final pagina = await repo.listar(antesDeId: 100, quantidade: 20);

      final req = adapter.requestsFor('GET notificacoes').single;
      expect(req.uri.queryParameters, {'antesDeId': '100', 'quantidade': '20'});
      expect(pagina.itens, isNotEmpty);
      expect(pagina.proximoAntesDeId, isNotNull);
    },
  );

  test('listar sem cursor usa quantidade 30 e não envia antesDeId', () async {
    final (repo, adapter) = await _criar({
      'GET notificacoes': [
        FakeResponse.json(200, _envelope(_fixture('notificacoes_fim.json'))),
      ],
    });
    final pagina = await repo.listar();
    final req = adapter.requestsFor('GET notificacoes').single;
    expect(req.uri.queryParameters, {'quantidade': '30'});
    expect(pagina.itens, isEmpty);
    expect(pagina.proximoAntesDeId, isNull);
  });

  test('listar com corpo malformado vira erro de resposta inválida', () async {
    final (repo, _) = await _criar({
      'GET notificacoes': [
        FakeResponse.json(200, _envelope({'itens': 'x'})),
        FakeResponse.json(200, _envelope(null)),
      ],
    });
    expect((await _falha(repo.listar())).code, AppErrorCode.erroInterno);
    expect((await _falha(repo.listar())).code, AppErrorCode.erroInterno);
  });

  test('contagemNaoLidas lê data.quantidade', () async {
    final (repo, adapter) = await _criar({
      'GET notificacoes/nao-lidas/contagem': [
        FakeResponse.json(200, _envelope({'quantidade': 4})),
        FakeResponse.json(200, _envelope({'quantidade': 'x'})),
      ],
    });
    expect(await repo.contagemNaoLidas(), 4);
    expect(
      (await _falha(repo.contagemNaoLidas())).code,
      AppErrorCode.erroInterno,
    );
    expect(adapter.calls('GET notificacoes/nao-lidas/contagem'), 2);
  });

  test('marcarLida e marcarTodasLidas usam POST e aceitam 204', () async {
    final (repo, adapter) = await _criar({
      'POST notificacoes/42/lida': [FakeResponse.text(204, '')],
      'POST notificacoes/lidas': [FakeResponse.text(204, '')],
    });
    await repo.marcarLida(42);
    await repo.marcarTodasLidas();
    expect(adapter.calls('POST notificacoes/42/lida'), 1);
    expect(adapter.calls('POST notificacoes/lidas'), 1);
  });

  test('marcarLida 404 lança naoEncontrado', () async {
    final (repo, _) = await _criar({
      'POST notificacoes/42/lida': [
        FakeResponse.json(404, {
          'success': false,
          'code': 'NOTIFICACAO_NAO_ENCONTRADA',
          'message': 'x',
        }),
      ],
    });
    expect(
      (await _falha(repo.marcarLida(42))).code,
      AppErrorCode.naoEncontrado,
    );
  });

  test('preferencias lê a lista', () async {
    final (repo, _) = await _criar({
      'GET preferencias-push': [
        FakeResponse.json(200, _envelope(_fixture('preferencias_push.json'))),
      ],
    });
    final prefs = await repo.preferencias();
    expect(prefs, hasLength(3));
    expect(prefs.firstWhere((p) => p.tipo == 'NotaLancada').ativo, isFalse);
  });

  test(
    "definirPreferencia('NotaLancada', false) faz PUT com {ativo:false}",
    () async {
      final (repo, adapter) = await _criar({
        'PUT preferencias-push/NotaLancada': [FakeResponse.text(204, '')],
      });
      await repo.definirPreferencia('NotaLancada', false);
      final req = adapter
          .requestsFor('PUT preferencias-push/NotaLancada')
          .single;
      expect(req.data, {'ativo': false});
    },
  );

  test('dispositivos lê a lista e revogarDispositivo usa DELETE', () async {
    final (repo, adapter) = await _criar({
      'GET devices': [
        FakeResponse.json(200, _envelope(_fixture('devices.json'))),
      ],
      'DELETE devices/2': [FakeResponse.text(204, '')],
    });
    final lista = await repo.dispositivos();
    expect(lista, hasLength(2));
    expect(lista.first.ehEsteDispositivo, isTrue);
    await repo.revogarDispositivo(2);
    expect(adapter.calls('DELETE devices/2'), 1);
  });

  test('definirPushToken(null) envia {pushToken: null}', () async {
    final (repo, adapter) = await _criar({
      'PUT devices/push-token': [
        FakeResponse.text(204, ''),
        FakeResponse.text(204, ''),
      ],
    });
    await repo.definirPushToken(null);
    await repo.definirPushToken('token-exemplo');
    final reqs = adapter.requestsFor('PUT devices/push-token');
    expect(reqs[0].data, {'pushToken': null});
    expect(reqs[1].data, {'pushToken': 'token-exemplo'});
  });

  test('erros: 503 MANUTENCAO e transporte viram AppException', () async {
    final (repo, _) = await _criar({
      'GET notificacoes/nao-lidas/contagem': [
        FakeResponse.json(503, {
          'success': false,
          'code': 'MANUTENCAO',
          'message': '',
        }),
        const FakeResponse.transportFailure(),
      ],
    });
    expect(
      (await _falha(repo.contagemNaoLidas())).code,
      AppErrorCode.manutencao,
    );
    expect((await _falha(repo.contagemNaoLidas())).code, AppErrorCode.offline);
  });
}
