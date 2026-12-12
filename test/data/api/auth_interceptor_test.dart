import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/errors/error_mapper.dart';
import 'package:segepes_app/data/api/auth_api.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_secure_store.dart';

const _base = 'https://api.exemplo.test/api/app/v1';

Map<String, Object?> _sessaoJson({
  String access = 'access-v1',
  String refresh = 'refresh-v1',
}) => <String, Object?>{
  'accessToken': access,
  'accessTokenExpiraEm': '2026-12-12T03:15:00Z',
  'refreshToken': refresh,
  'refreshTokenExpiraEm': '2027-01-11T03:00:00Z',
  'deveTrocarSenha': false,
  'contextoAtual': <String, Object?>{
    'instituicaoId': 7,
    'nomeInstituicao': 'Escola X',
    'perfil': 'Aluno',
  },
  'contextosDisponiveis': <Object?>[],
};

SessaoApp _sessao({
  String access = 'access-v1',
  String refresh = 'refresh-v1',
}) => SessaoApp.fromJson(_sessaoJson(access: access, refresh: refresh));

FakeResponse _ok(Object data) =>
    FakeResponse.json(200, {'success': true, 'data': data});

FakeResponse _refreshOk({
  String access = 'access-v2',
  String refresh = 'refresh-v2',
}) => _ok(_sessaoJson(access: access, refresh: refresh));

FakeResponse _naoAutenticado() => FakeResponse.json(401, {
  'success': false,
  'code': 'NAO_AUTENTICADO',
  'message': 'x',
});

FakeResponse _sessaoInvalida() => FakeResponse.json(401, {
  'success': false,
  'code': 'SESSAO_INVALIDA',
  'message': 'x',
});

class _Harness {
  _Harness(
    Map<String, List<FakeResponse>> routes, {
    Duration delay = Duration.zero,
    bool comSessao = true,
    Future<void> Function(_Harness h, RequestOptions o)? aoRequisitar,
  }) {
    adapter = FakeHttpAdapter(
      routes,
      delay: delay,
      onFetch: aoRequisitar == null ? null : (o) => aoRequisitar(this, o),
    );
    sessions = SessionStore(store, uuidGenerator: () => 'instalacao-fake');
    final authApi = AuthApi(buildRawDio(baseUrl: _base, adapter: adapter));
    dio = buildAuthedDio(
      baseUrl: _base,
      sessions: sessions,
      adapter: adapter,
      refresh: (rt, inst) {
        refreshTokensUsados.add(rt);
        return authApi.refresh(refreshToken: rt, instalacaoId: inst);
      },
      onSessionExpired: () => expirou++,
      delay: (d) async => esperas.add(d),
    );
    if (comSessao) pronto = sessions.save(_sessao());
  }

  late final FakeHttpAdapter adapter;
  final store = InMemorySecureStore(latency: const Duration(milliseconds: 1));
  late final SessionStore sessions;
  late final Dio dio;
  Future<void> pronto = Future<void>.value();
  int expirou = 0;
  final List<String> refreshTokensUsados = [];
  final List<Duration> esperas = [];

  Future<Response<dynamic>> get(String path) async {
    await pronto;
    return dio.get<dynamic>(path);
  }
}

Future<AppException> _falha(Future<Object?> f) async {
  try {
    await f;
  } on DioException catch (e) {
    return appExceptionOf(e);
  }
  fail('esperava falha');
}

void main() {
  test('adiciona_bearer_da_sessao_guardada', () async {
    final h = _Harness({
      'GET aluno/x': [
        _ok({'v': 1}),
      ],
    });
    final r = await h.get('aluno/x');
    expect(r.statusCode, 200);
    expect(h.adapter.authorizationsFor('GET aluno/x'), ['Bearer access-v1']);
    expect(h.adapter.calls('POST auth/refresh'), 0);
  });

  test('tres_401_simultaneos_fazem_um_unico_refresh', () async {
    final h = _Harness({
      'GET aluno/x': [
        _naoAutenticado(),
        _naoAutenticado(),
        _naoAutenticado(),
        _ok({'n': 1}),
        _ok({'n': 2}),
        _ok({'n': 3}),
      ],
      'POST auth/refresh': [_refreshOk()],
    }, delay: const Duration(milliseconds: 20));
    await h.pronto;

    final rs = await Future.wait([
      h.dio.get<dynamic>('aluno/x'),
      h.dio.get<dynamic>('aluno/x'),
      h.dio.get<dynamic>('aluno/x'),
    ]);

    expect(rs.map((r) => r.statusCode), [200, 200, 200]);
    expect(h.adapter.calls('POST auth/refresh'), 1);
    expect(h.adapter.calls('GET aluno/x'), 6);
    expect(h.adapter.authorizationsFor('GET aluno/x'), [
      'Bearer access-v1',
      'Bearer access-v1',
      'Bearer access-v1',
      'Bearer access-v2',
      'Bearer access-v2',
      'Bearer access-v2',
    ]);
    expect(h.refreshTokensUsados, ['refresh-v1']);
    expect(h.expirou, 0);
  });

  test('novo_par_de_tokens_e_salvo_antes_do_retry', () async {
    final vistas = <SessaoApp?>[];
    final h = _Harness(
      {
        'GET aluno/x': [_naoAutenticado(), _ok({})],
        'POST auth/refresh': [_refreshOk()],
      },
      aoRequisitar: (h, o) async {
        // Sessão guardada no instante em que cada chamada a /x chega.
        if (o.path.endsWith('aluno/x')) vistas.add(await h.sessions.load());
      },
    );
    final r = await h.get('aluno/x');

    expect(r.statusCode, 200);
    expect(h.adapter.authorizationsFor('GET aluno/x'), [
      'Bearer access-v1',
      'Bearer access-v2',
    ]);
    expect(vistas[0]!.accessToken, 'access-v1');
    // Na repetição o par novo (access e refresh) já estava guardado.
    expect(vistas[1]!.accessToken, 'access-v2');
    expect(vistas[1]!.refreshToken, 'refresh-v2');
  });

  test('retry_acontece_uma_vez', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado(), _naoAutenticado()],
      'POST auth/refresh': [_refreshOk()],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.sessaoInvalida);
    expect(h.expirou, 1);
    expect(h.adapter.calls('POST auth/refresh'), 1);
    expect(h.adapter.calls('GET aluno/x'), 2);
    expect(await h.sessions.load(), isNull);
  });

  test('tres_retries_com_401_avisam_sessao_expirada_uma_vez', () async {
    final h = _Harness({
      'GET aluno/x': List.generate(6, (_) => _naoAutenticado()),
      'POST auth/refresh': [_refreshOk()],
    }, delay: const Duration(milliseconds: 20));
    await h.pronto;
    final falhas = await Future.wait([
      _falha(h.dio.get<dynamic>('aluno/x')),
      _falha(h.dio.get<dynamic>('aluno/x')),
      _falha(h.dio.get<dynamic>('aluno/x')),
    ]);
    expect(
      falhas.map((e) => e.code),
      everyElement(AppErrorCode.sessaoInvalida),
    );
    expect(h.expirou, 1);
    expect(h.adapter.calls('POST auth/refresh'), 1);
    expect(h.adapter.calls('GET aluno/x'), 6);
  });

  test('refresh_com_401_sessao_invalida_limpa_sessao_e_avisa', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado()],
      'POST auth/refresh': [_sessaoInvalida()],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.sessaoInvalida);
    expect(await h.sessions.load(), isNull);
    expect(h.expirou, 1);
    expect(h.adapter.calls('GET aluno/x'), 1);
    expect(h.adapter.calls('POST auth/refresh'), 1);
  });

  test('falha_de_rede_no_refresh_nao_apaga_a_sessao', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado()],
      'POST auth/refresh': [
        const FakeResponse.transportFailure(),
        const FakeResponse.transportFailure(),
      ],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.offline);
    expect(h.adapter.calls('POST auth/refresh'), 2);
    expect(h.refreshTokensUsados, ['refresh-v1', 'refresh-v1']);
    expect(h.esperas, hasLength(1));
    final s = await h.sessions.load();
    expect(s, isNotNull);
    expect(s!.refreshToken, 'refresh-v1');
    expect(h.expirou, 0);
  });

  test('falha_de_rede_no_refresh_com_sucesso_na_segunda_tentativa', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado(), _ok({})],
      'POST auth/refresh': [
        const FakeResponse.transportFailure(),
        _refreshOk(),
      ],
    });
    final r = await h.get('aluno/x');
    expect(r.statusCode, 200);
    expect(h.refreshTokensUsados, ['refresh-v1', 'refresh-v1']);
    expect(h.adapter.authorizationsFor('GET aluno/x').last, 'Bearer access-v2');
    expect(h.expirou, 0);
  });

  test('refresh_com_503_ou_429_mantem_sessao', () async {
    for (final resposta in <FakeResponse>[
      FakeResponse.json(503, {
        'success': false,
        'code': 'MANUTENCAO',
        'message': 'Em manutencao.',
      }),
      FakeResponse.text(429, 'Too Many Requests'),
      FakeResponse.text(
        502,
        '<html>bad gateway</html>',
        contentType: 'text/html',
      ),
    ]) {
      final h = _Harness({
        'GET aluno/x': [_naoAutenticado()],
        'POST auth/refresh': [resposta],
      });
      final e = await _falha(h.get('aluno/x'));
      expect(
        e.code,
        anyOf(
          AppErrorCode.manutencao,
          AppErrorCode.muitasRequisicoes,
          AppErrorCode.erroInterno,
        ),
      );
      expect(await h.sessions.load(), isNotNull);
      expect(h.expirou, 0);
      expect(h.adapter.calls('POST auth/refresh'), 1);
      expect(h.adapter.calls('GET aluno/x'), 1);
    }
  });

  test('401_SESSAO_INVALIDA_em_qualquer_rota_avisa_sessao_expirada', () async {
    final h = _Harness({
      'GET aluno/x': [_sessaoInvalida()],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.sessaoInvalida);
    expect(h.expirou, 1);
    expect(await h.sessions.load(), isNull);
    expect(h.adapter.calls('POST auth/refresh'), 0);
    expect(h.adapter.calls('GET aluno/x'), 1);
  });

  test('requisicao_de_refresh_nao_dispara_refresh', () async {
    final h = _Harness({
      'POST auth/refresh': [_naoAutenticado()],
    });
    await h.pronto;
    final r = await h.dio.post<dynamic>(
      'auth/refresh',
      data: {'refreshToken': 'r', 'instalacaoId': 'i'},
      options: Options(extra: {'skipAuth': true}),
    );
    // A resposta 401 chega ao chamador, sem refresh e sem header.
    expect(r.statusCode, 401);
    expect(h.adapter.calls('POST auth/refresh'), 1);
    expect(h.adapter.authorizationsFor('POST auth/refresh'), [null]);
    expect(h.expirou, 0);
    expect(await h.sessions.load(), isNotNull);
  });

  test('sem_sessao_nao_envia_header_e_nao_tenta_refresh', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado()],
    }, comSessao: false);
    final r = await h.get('aluno/x');
    expect(r.statusCode, 401);
    expect(
      mapError(statusCode: 401, body: decodeBody(r)).code,
      AppErrorCode.naoAutenticado,
    );
    expect(h.adapter.authorizationsFor('GET aluno/x'), [null]);
    expect(h.adapter.calls('POST auth/refresh'), 0);
    expect(h.expirou, 0);
  });

  test('429_texto_puro_vira_muitasRequisicoes_sem_quebrar', () async {
    final h = _Harness({
      'GET aluno/x': [FakeResponse.text(429, 'Too Many Requests')],
    });
    final r = await h.get('aluno/x');
    expect(r.statusCode, 429);
    expect(decodeBody(r), 'Too Many Requests');
    final e = mapError(statusCode: r.statusCode, body: decodeBody(r));
    expect(e.code, AppErrorCode.muitasRequisicoes);
    expect(h.adapter.calls('POST auth/refresh'), 0);
  });

  test('corpo_html_em_502_vira_erroInterno', () async {
    final h = _Harness({
      'GET aluno/x': [
        FakeResponse.text(
          502,
          '<html><body>Bad Gateway</body></html>',
          contentType: 'text/html',
        ),
      ],
    });
    final r = await h.get('aluno/x');
    expect(r.statusCode, 502);
    final e = mapError(statusCode: r.statusCode, body: decodeBody(r));
    expect(e.code, AppErrorCode.erroInterno);
    expect(e.podeUsarCache, isTrue);
  });

  test('resposta_2xx_passa_e_decodeBody_le_json', () async {
    final h = _Harness({
      'GET aluno/x': [
        _ok({'v': 1}),
      ],
    });
    final r = await h.get('aluno/x');
    expect(unwrapData(decodeBody(r)), {'v': 1});
  });

  test('falha_de_transporte_em_requisicao_comum_vira_offline', () async {
    final h = _Harness({
      'GET aluno/x': [const FakeResponse.transportFailure()],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.offline);
    expect(await h.sessions.load(), isNotNull);
    expect(h.expirou, 0);
  });

  test('falha_de_transporte_no_retry_vira_offline_sem_apagar_sessao', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado(), const FakeResponse.transportFailure()],
      'POST auth/refresh': [_refreshOk()],
    });
    final e = await _falha(h.get('aluno/x'));
    expect(e.code, AppErrorCode.offline);
    final s = await h.sessions.load();
    expect(s!.accessToken, 'access-v2');
    expect(h.expirou, 0);
  });

  test('401_tardio_com_token_ja_renovado_repete_sem_novo_refresh', () async {
    // B sai com o token antigo, mas só recebe o 401 depois que o refresh
    // disparado por A terminou: repete com o token novo, sem novo refresh.
    final h = _Harness({
      'GET aluno/a': [_naoAutenticado(), _ok({})],
      'GET aluno/b': [
        FakeResponse.json(401, {
          'success': false,
          'code': 'NAO_AUTENTICADO',
          'message': 'x',
        }, delay: const Duration(milliseconds: 150)),
        _ok({}),
      ],
      'POST auth/refresh': [_refreshOk()],
    });
    await h.pronto;
    final rs = await Future.wait([
      h.dio.get<dynamic>('aluno/a'),
      h.dio.get<dynamic>('aluno/b'),
    ]);
    expect(rs.map((r) => r.statusCode), [200, 200]);
    expect(h.adapter.calls('POST auth/refresh'), 1);
    expect(h.adapter.authorizationsFor('GET aluno/b'), [
      'Bearer access-v1',
      'Bearer access-v2',
    ]);
  });

  test('toString_e_mensagens_nao_vazam_tokens', () async {
    final h = _Harness({
      'GET aluno/x': [_naoAutenticado(), _naoAutenticado()],
      'POST auth/refresh': [_refreshOk()],
    });
    final e = await _falha(h.get('aluno/x'));
    for (final texto in [e.toString(), e.message]) {
      expect(texto, isNot(contains('access-v')));
      expect(texto, isNot(contains('refresh-v')));
    }
  });
}
