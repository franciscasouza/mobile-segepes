import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/api/me_api.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_secure_store.dart';

const _base = 'https://api.exemplo.test/api/app/v1';

Map<String, Object?> _contexto(String perfil) => {
  'instituicaoId': 7,
  'nomeInstituicao': 'Escola X',
  'perfil': perfil,
};

Map<String, Object?> _sessaoJson() => {
  'accessToken': 'access-novo',
  'accessTokenExpiraEm': '2026-12-12T03:15:00Z',
  'refreshToken': 'refresh-novo',
  'refreshTokenExpiraEm': '2027-01-11T03:00:00Z',
  'deveTrocarSenha': false,
  'contextoAtual': _contexto('Professor'),
  'contextosDisponiveis': [_contexto('Professor'), _contexto('Aluno')],
};

Map<String, Object?> _meJson() => {
  'nome': 'Nome Exemplo',
  'cpfMascarado': '***.***.***-00',
  'contextoAtual': _contexto('Aluno'),
  'contextosDisponiveis': [_contexto('Aluno')],
  'deveTrocarSenha': false,
};

Future<MeApi> _api(
  FakeHttpAdapter adapter, {
  void Function()? aoExpirar,
}) async {
  final sessions = SessionStore(InMemorySecureStore());
  await sessions.save(
    SessaoApp.fromJson({..._sessaoJson(), 'accessToken': 'access-1'}),
  );
  final dio = buildAuthedDio(
    baseUrl: _base,
    sessions: sessions,
    refresh: (_, _) async => throw StateError('sem refresh neste teste'),
    onSessionExpired: aoExpirar ?? () {},
    adapter: adapter,
    delay: (_) async {},
  );
  return MeApi(dio);
}

Future<AppException> _falha(Future<Object?> f) async {
  try {
    await f;
  } on AppException catch (e) {
    return e;
  }
  fail('esperava AppException');
}

Map<String, Object?> _envelope(Object? data) => {'success': true, 'data': data};

void main() {
  test('me devolve MeApp do envelope data', () async {
    final adapter = FakeHttpAdapter({
      'GET me': [FakeResponse.json(200, _envelope(_meJson()))],
    });
    final me = await (await _api(adapter)).me();
    expect(me.nome, 'Nome Exemplo');
    expect(me.contextoAtual.perfil, PerfilApp.aluno);
    expect(adapter.authorizationsFor('GET me'), ['Bearer access-1']);
  });

  test('trocarSenha envia o corpo certo e devolve a sessão', () async {
    final adapter = FakeHttpAdapter({
      'POST auth/trocar-senha': [
        FakeResponse.json(200, _envelope(_sessaoJson())),
      ],
    });
    final s = await (await _api(adapter)).trocarSenha(
      senhaAtual: 'atual-fake',
      novaSenha: 'nova-fake',
      confirmarSenha: 'nova-fake',
    );
    expect(s.accessToken, 'access-novo');
    expect(adapter.requestsFor('POST auth/trocar-senha').single.data, {
      'senhaAtual': 'atual-fake',
      'novaSenha': 'nova-fake',
      'confirmarSenha': 'nova-fake',
    });
  });

  test('trocarContexto envia SÓ instituicaoId e perfil', () async {
    final adapter = FakeHttpAdapter({
      'POST auth/contexto': [FakeResponse.json(200, _envelope(_sessaoJson()))],
    });
    await (await _api(adapter)).trocarContexto(
      const ContextoApp(
        instituicaoId: 7,
        nomeInstituicao: 'Escola X',
        perfil: PerfilApp.professor,
      ),
    );
    expect(adapter.requestsFor('POST auth/contexto').single.data, {
      'instituicaoId': 7,
      'perfil': 'Professor',
    });
  });

  test('trocarContexto recusa perfil desconhecido sem chamar a rede', () async {
    final adapter = FakeHttpAdapter({});
    final e = await _falha(
      (await _api(adapter)).trocarContexto(
        const ContextoApp(
          instituicaoId: 7,
          nomeInstituicao: 'Escola X',
          perfil: PerfilApp.desconhecido,
        ),
      ),
    );
    expect(e.code, AppErrorCode.requisicaoInvalida);
    expect(adapter.requests, isEmpty);
  });

  test('logout aceita 204 sem corpo', () async {
    final adapter = FakeHttpAdapter({
      'POST auth/logout': [FakeResponse.text(204, '')],
    });
    await (await _api(adapter)).logout();
    expect(adapter.calls('POST auth/logout'), 1);
  });

  test('400 com message vira requisicaoInvalida com a message', () async {
    final adapter = FakeHttpAdapter({
      'POST auth/trocar-senha': [
        FakeResponse.json(400, {
          'success': false,
          'code': 'REQUISICAO_INVALIDA',
          'message': 'Senha atual incorreta.',
        }),
      ],
    });
    final e = await _falha(
      (await _api(adapter))
          .trocarSenha(senhaAtual: 'a', novaSenha: 'b', confirmarSenha: 'b'),
    );
    expect(e.code, AppErrorCode.requisicaoInvalida);
    expect(e.message, 'Senha atual incorreta.');
  });

  test('403 PERFIL_NAO_DISPONIVEL_NO_APP no contexto', () async {
    final adapter = FakeHttpAdapter({
      'POST auth/contexto': [
        FakeResponse.json(403, {
          'success': false,
          'code': 'PERFIL_NAO_DISPONIVEL_NO_APP',
          'message': 'Contexto indisponível.',
        }),
      ],
    });
    final e = await _falha(
      (await _api(adapter)).trocarContexto(
        const ContextoApp(
          instituicaoId: 9,
          nomeInstituicao: 'Outra',
          perfil: PerfilApp.aluno,
        ),
      ),
    );
    expect(e.code, AppErrorCode.perfilNaoDisponivel);
    expect(e.message, 'Contexto indisponível.');
  });

  test('503 MANUTENCAO vira manutencao', () async {
    final adapter = FakeHttpAdapter({
      'GET me': [
        FakeResponse.json(503, {
          'success': false,
          'code': 'MANUTENCAO',
          'message': '',
        }),
      ],
    });
    final e = await _falha((await _api(adapter)).me());
    expect(e.code, AppErrorCode.manutencao);
    expect(e.message, isNotEmpty);
  });

  test('falha de transporte vira offline', () async {
    final adapter = FakeHttpAdapter({
      'GET me': [const FakeResponse.transportFailure()],
    });
    final e = await _falha((await _api(adapter)).me());
    expect(e.code, AppErrorCode.offline);
  });

  test(
    'SESSAO_INVALIDA chega como sessaoInvalida e avisa o interceptor',
    () async {
      var avisos = 0;
      final adapter = FakeHttpAdapter({
        'GET me': [
          FakeResponse.json(401, {
            'success': false,
            'code': 'SESSAO_INVALIDA',
            'message': 'x',
          }),
        ],
      });
      final e = await _falha(
        (await _api(adapter, aoExpirar: () => avisos++)).me(),
      );
      expect(e.code, AppErrorCode.sessaoInvalida);
      expect(avisos, 1);
    },
  );

  test('2xx com corpo fora do envelope vira resposta inválida', () async {
    final adapter = FakeHttpAdapter({
      'GET me': [
        FakeResponse.text(200, '<html></html>', contentType: 'text/html'),
      ],
      'POST auth/contexto': [
        FakeResponse.json(200, _envelope({'accessToken': 1})),
      ],
    });
    final api = await _api(adapter);
    expect((await _falha(api.me())).code, AppErrorCode.erroInterno);
    expect(
      (await _falha(
        api.trocarContexto(
          const ContextoApp(
            instituicaoId: 7,
            nomeInstituicao: 'Escola X',
            perfil: PerfilApp.aluno,
          ),
        ),
      )).code,
      AppErrorCode.erroInterno,
    );
  });
}
