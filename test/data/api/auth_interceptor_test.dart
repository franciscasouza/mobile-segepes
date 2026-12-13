import 'dart:async';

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

FakeResponse _senhaTroca() => FakeResponse.json(403, {
  'success': false,
  'code': 'SENHA_TROCA_OBRIGATORIA',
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
      onSenhaTrocaObrigatoria: () => senhaTroca++,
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
  int senhaTroca = 0;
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

  group('guarda de sessão tardia (401 de outra sessão)', () {
    SessaoApp outraSessao() =>
        _sessao(access: 'access-b', refresh: 'refresh-b');

    test(
      '401_SESSAO_INVALIDA_de_sessao_anterior_nao_apaga_a_sessao_nova',
      () async {
        // A requisição saiu com o token A; antes da resposta, outro usuário
        // (B) entrou. O 401 tardio de A não pode apagar B nem avisar expiração.
        final h = _Harness(
          {
            'GET aluno/x': [_sessaoInvalida()],
          },
          aoRequisitar: (h, o) async {
            if (o.path.endsWith('aluno/x')) {
              await h.sessions.save(outraSessao());
            }
          },
        );
        final e = await _falha(h.get('aluno/x'));
        expect(e.code, AppErrorCode.cancelado);
        expect((await h.sessions.load())!.accessToken, 'access-b');
        expect(h.expirou, 0);
        expect(h.adapter.calls('POST auth/refresh'), 0);
      },
    );

    test(
      '401_NAO_AUTENTICADO_de_sessao_anterior_nao_repete_com_token_novo',
      () async {
        final h = _Harness(
          {
            'GET aluno/x': [_naoAutenticado()],
          },
          aoRequisitar: (h, o) async {
            if (o.path.endsWith('aluno/x')) {
              await h.sessions.save(outraSessao());
            }
          },
        );
        final e = await _falha(h.get('aluno/x'));
        expect(e.code, AppErrorCode.cancelado);
        expect(h.adapter.calls('GET aluno/x'), 1);
        expect(h.adapter.authorizationsFor('GET aluno/x'), [
          'Bearer access-v1',
        ]);
        expect(h.adapter.calls('POST auth/refresh'), 0);
        expect((await h.sessions.load())!.accessToken, 'access-b');
        expect(h.expirou, 0);
      },
    );

    test(
      '401_de_sessao_anterior_durante_refresh_da_nova_nao_usa_o_token_novo',
      () async {
        // A requisição de A volta com 401 enquanto (ou depois que) B renova o
        // próprio token: nunca é repetida com o token de B.
        final liberarA = Completer<void>();
        final liberarRefresh = Completer<void>();
        final refreshChegou = Completer<void>();
        final h = _Harness(
          {
            'GET aluno/a': [_naoAutenticado()],
            'GET aluno/b': [_naoAutenticado(), _ok({})],
            'POST auth/refresh': [
              _refreshOk(access: 'access-b2', refresh: 'refresh-b2'),
            ],
          },
          aoRequisitar: (h, o) async {
            if (o.path.endsWith('aluno/a')) await liberarA.future;
            if (o.path.endsWith('auth/refresh')) {
              refreshChegou.complete();
              await liberarRefresh.future;
            }
          },
        );
        await h.pronto;
        final fa = _falha(h.dio.get<dynamic>('aluno/a'));
        // Garante que a requisição de A já saiu com o token A.
        while (h.adapter.calls('GET aluno/a') == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        await h.sessions.save(outraSessao());
        final fb = h.dio.get<dynamic>('aluno/b');
        await refreshChegou.future;
        liberarA.complete();
        liberarRefresh.complete();

        final rb = await fb;
        final ea = await fa;
        expect(rb.statusCode, 200);
        expect(ea.code, AppErrorCode.cancelado);
        expect(h.adapter.authorizationsFor('GET aluno/a'), [
          'Bearer access-v1',
        ]);
        expect(h.adapter.authorizationsFor('GET aluno/b'), [
          'Bearer access-b',
          'Bearer access-b2',
        ]);
        expect(h.refreshTokensUsados, ['refresh-b']);
        expect(h.expirou, 0);
      },
    );

    test('atalho_legitimo_repete_com_o_sucessor_sem_novo_refresh', () async {
      // Requisição 2 saiu com A; a 1 renovou A -> A' antes de a 2 voltar:
      // a 2 é repetida com A' sem um segundo refresh (gate por Completer).
      final liberar2 = Completer<void>();
      final h = _Harness(
        {
          'GET aluno/um': [_naoAutenticado(), _ok({})],
          'GET aluno/dois': [_naoAutenticado(), _ok({})],
          'POST auth/refresh': [_refreshOk()],
        },
        aoRequisitar: (h, o) async {
          if (o.path.endsWith('aluno/dois')) await liberar2.future;
        },
      );
      await h.pronto;
      final f2 = h.dio.get<dynamic>('aluno/dois');
      final r1 = await h.dio.get<dynamic>('aluno/um');
      liberar2.complete();
      final r2 = await f2;

      expect([r1.statusCode, r2.statusCode], [200, 200]);
      expect(h.adapter.calls('POST auth/refresh'), 1);
      expect(h.adapter.authorizationsFor('GET aluno/dois'), [
        'Bearer access-v1',
        'Bearer access-v2',
      ]);
      expect(h.expirou, 0);
    });

    test(
      'requisicoes_concorrentes_com_refresh_recusado_avisam_uma_vez',
      () async {
        final todasSairam = Completer<void>();
        var saidas = 0;
        final h = _Harness(
          {
            'GET aluno/x': List.generate(3, (_) => _naoAutenticado()),
            'POST auth/refresh': [_sessaoInvalida()],
          },
          aoRequisitar: (h, o) async {
            if (!o.path.endsWith('aluno/x')) return;
            if (++saidas == 3) todasSairam.complete();
            await todasSairam.future;
          },
        );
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
        expect(h.adapter.calls('GET aluno/x'), 3);
        expect(await h.sessions.load(), isNull);
      },
    );

    test('qualquer_401_do_refresh_vale_como_sessao_invalida', () async {
      final h = _Harness({
        'GET aluno/x': [_naoAutenticado()],
        'POST auth/refresh': [_naoAutenticado()],
      });
      final e = await _falha(h.get('aluno/x'));
      expect(e.code, AppErrorCode.sessaoInvalida);
      expect(await h.sessions.load(), isNull);
      expect(h.expirou, 1);
    });

    test(
      'refresh_que_termina_depois_de_novo_login_nao_sobrescreve_a_sessao',
      () async {
        final h = _Harness(
          {
            'GET aluno/x': [_naoAutenticado()],
            'POST auth/refresh': [_refreshOk()],
          },
          aoRequisitar: (h, o) async {
            if (o.path.endsWith('auth/refresh')) {
              await h.sessions.save(outraSessao());
            }
          },
        );
        final e = await _falha(h.get('aluno/x'));
        expect(e.code, AppErrorCode.cancelado);
        expect((await h.sessions.load())!.accessToken, 'access-b');
        expect(h.adapter.calls('GET aluno/x'), 1);
        expect(h.expirou, 0);
      },
    );
  });

  group('403 SENHA_TROCA_OBRIGATORIA', () {
    test('403_na_repeticao_depois_do_refresh_avisa_uma_vez', () async {
      // O token antigo ainda é aceito; o primeiro com a marca de troca é o
      // do refresh. As três repetições recebem 403: um único aviso.
      final todasSairam = Completer<void>();
      var saidas = 0;
      final h = _Harness(
        {
          'GET aluno/x': [
            ...List.generate(3, (_) => _naoAutenticado()),
            ...List.generate(3, (_) => _senhaTroca()),
          ],
          'POST auth/refresh': [_refreshOk()],
        },
        aoRequisitar: (h, o) async {
          if (!o.path.endsWith('aluno/x') || saidas >= 3) return;
          if (++saidas == 3) todasSairam.complete();
          await todasSairam.future;
        },
      );
      await h.pronto;
      final rs = await Future.wait([
        h.dio.get<dynamic>('aluno/x'),
        h.dio.get<dynamic>('aluno/x'),
        h.dio.get<dynamic>('aluno/x'),
      ]);
      expect(rs.map((r) => r.statusCode), [403, 403, 403]);
      expect(h.adapter.calls('POST auth/refresh'), 1);
      expect(h.senhaTroca, 1);
      expect(h.expirou, 0);
    });

    test('403_na_repeticao_pelo_atalho_do_sucessor_avisa', () async {
      final liberar2 = Completer<void>();
      final h = _Harness(
        {
          'GET aluno/um': [_naoAutenticado(), _ok({})],
          'GET aluno/dois': [_naoAutenticado(), _senhaTroca()],
          'POST auth/refresh': [_refreshOk()],
        },
        aoRequisitar: (h, o) async {
          if (o.path.endsWith('aluno/dois')) await liberar2.future;
        },
      );
      await h.pronto;
      final f2 = h.dio.get<dynamic>('aluno/dois');
      await h.dio.get<dynamic>('aluno/um');
      liberar2.complete();
      final r2 = await f2;
      expect(r2.statusCode, 403);
      expect(h.adapter.calls('POST auth/refresh'), 1);
      expect(
        h.adapter.authorizationsFor('GET aluno/dois').last,
        'Bearer access-v2',
      );
      expect(h.senhaTroca, 1);
    });

    test('403_tardio_de_sessao_anterior_nao_avisa', () async {
      // A saiu e B entrou com o 403 de A ainda em voo: B não vai para a
      // troca de senha.
      final h = _Harness(
        {
          'GET aluno/x': [_senhaTroca()],
        },
        aoRequisitar: (h, o) async {
          await h.sessions.save(
            _sessao(access: 'access-b', refresh: 'refresh-b'),
          );
        },
      );
      final r = await h.get('aluno/x');
      expect(r.statusCode, 403);
      expect(h.senhaTroca, 0);
      expect((await h.sessions.load())!.accessToken, 'access-b');
    });

    test(
      'requisicoes_concorrentes_avisam_uma_vez_e_o_403_chega_ao_chamador',
      () async {
        final todasSairam = Completer<void>();
        var saidas = 0;
        final h = _Harness(
          {'GET aluno/x': List.generate(3, (_) => _senhaTroca())},
          aoRequisitar: (h, o) async {
            if (++saidas == 3) todasSairam.complete();
            await todasSairam.future;
          },
        );
        await h.pronto;
        final rs = await Future.wait([
          h.dio.get<dynamic>('aluno/x'),
          h.dio.get<dynamic>('aluno/x'),
          h.dio.get<dynamic>('aluno/x'),
        ]);
        expect(rs.map((r) => r.statusCode), [403, 403, 403]);
        expect(
          mapError(statusCode: 403, body: decodeBody(rs.first)).code,
          AppErrorCode.senhaTrocaObrigatoria,
        );
        expect(h.senhaTroca, 1);
        expect(h.expirou, 0);
        expect(h.adapter.calls('POST auth/refresh'), 0);
        expect(await h.sessions.load(), isNotNull);
      },
    );

    test('nova_sessao_com_403_avisa_de_novo', () async {
      // Depois da troca de senha (token novo), outro 403 volta a avisar.
      final h = _Harness({
        'GET aluno/x': [_senhaTroca(), _senhaTroca(), _senhaTroca()],
      });
      await h.get('aluno/x');
      await h.get('aluno/x');
      expect(h.senhaTroca, 1);
      await h.sessions.save(_sessao(access: 'access-nova'));
      await h.get('aluno/x');
      expect(h.senhaTroca, 2);
    });

    test('requisicao_skipAuth_com_403_nao_avisa', () async {
      final h = _Harness({
        'POST auth/login': [_senhaTroca()],
      });
      await h.pronto;
      final r = await h.dio.post<dynamic>(
        'auth/login',
        data: const <String, Object?>{},
        options: Options(extra: {'skipAuth': true}),
      );
      expect(r.statusCode, 403);
      expect(h.senhaTroca, 0);
    });

    test('outro_403_nao_avisa', () async {
      final h = _Harness({
        'GET aluno/x': [
          FakeResponse.json(403, {
            'success': false,
            'code': 'PERFIL_NAO_DISPONIVEL_NO_APP',
            'message': 'x',
          }),
        ],
      });
      final r = await h.get('aluno/x');
      expect(r.statusCode, 403);
      expect(h.senhaTroca, 0);
    });
  });
}
