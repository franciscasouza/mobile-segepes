import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/auth_api.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/storage/device_info.dart';

import '../../support/fake_http_adapter.dart';

const _base = 'https://api.exemplo.test/api/app/v1';

Map<String, Object?> _sessaoJson() => <String, Object?>{
  'accessToken': 'access-fake',
  'accessTokenExpiraEm': '2026-12-12T03:15:00Z',
  'refreshToken': 'refresh-fake',
  'refreshTokenExpiraEm': '2027-01-11T03:00:00Z',
  'deveTrocarSenha': false,
  'contextoAtual': <String, Object?>{
    'instituicaoId': 7,
    'nomeInstituicao': 'Escola X',
    'perfil': 'Aluno',
  },
  'contextosDisponiveis': <Object?>[
    <String, Object?>{
      'instituicaoId': 7,
      'nomeInstituicao': 'Escola X',
      'perfil': 'Aluno',
    },
  ],
};

AuthApi _api(FakeHttpAdapter adapter) =>
    AuthApi(buildRawDio(baseUrl: _base, adapter: adapter));

const _device = DeviceDescriptor(
  plataforma: 'Android',
  versaoApp: '1.0.0',
  modelo: 'Aparelho Teste',
);

Future<AppException> _falha(Future<Object?> f) async {
  try {
    await f;
  } on AppException catch (e) {
    return e;
  }
  fail('esperava AppException');
}

void main() {
  group('AuthApi.login', () {
    test('envia_corpo_exato_e_devolve_sessao', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/login': [
          FakeResponse.json(200, {'success': true, 'data': _sessaoJson()}),
        ],
      });
      final sessao = await _api(adapter).login(
        cpf: '00000000000',
        senha: 'senha-fake',
        instalacaoId: 'instalacao-fake',
        device: _device,
      );
      expect(sessao.accessToken, 'access-fake');
      expect(sessao.refreshToken, 'refresh-fake');
      expect(sessao.contextoAtual.instituicaoId, 7);

      final req = adapter.requestsFor('POST auth/login').single;
      expect(req.data, <String, Object?>{
        'cpf': '00000000000',
        'senha': 'senha-fake',
        'instalacaoId': 'instalacao-fake',
        'plataforma': 'Android',
        'versaoApp': '1.0.0',
        'modelo': 'Aparelho Teste',
      });
      expect(req.headers['Authorization'], isNull);
    });

    test('omite_modelo_quando_nulo', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/login': [
          FakeResponse.json(200, {'success': true, 'data': _sessaoJson()}),
        ],
      });
      await _api(adapter).login(
        cpf: '00000000000',
        senha: 'senha-fake',
        instalacaoId: 'instalacao-fake',
        device: const DeviceDescriptor(plataforma: 'Ios', versaoApp: '2.0.0'),
      );
      final data = adapter.requestsFor('POST auth/login').single.data as Map;
      expect(data.containsKey('modelo'), isFalse);
      expect(data['plataforma'], 'Ios');
    });

    test('401_CREDENCIAIS_INVALIDAS_mantem_a_mensagem_do_servidor', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/login': [
          FakeResponse.json(401, {
            'success': false,
            'code': 'CREDENCIAIS_INVALIDAS',
            'message': 'Mensagem do servidor.',
          }),
        ],
      });
      final e = await _falha(
        _api(adapter).login(
          cpf: '00000000000',
          senha: 'senha-fake',
          instalacaoId: 'i',
          device: _device,
        ),
      );
      expect(e.code, AppErrorCode.credenciaisInvalidas);
      expect(e.message, 'Mensagem do servidor.');
      expect(e.statusCode, 401);
    });

    test('falha_de_transporte_vira_offline', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/login': [const FakeResponse.transportFailure()],
      });
      final e = await _falha(
        _api(adapter).login(
          cpf: '00000000000',
          senha: 'senha-fake',
          instalacaoId: 'i',
          device: _device,
        ),
      );
      expect(e.code, AppErrorCode.offline);
    });

    test('corpo_2xx_sem_formato_esperado_vira_resposta_invalida', () async {
      for (final resposta in <FakeResponse>[
        FakeResponse.json(200, {'success': true}),
        FakeResponse.json(200, {'success': true, 'data': 'texto'}),
        // TypeError de fromJson (campo obrigatório ausente).
        FakeResponse.json(200, {
          'success': true,
          'data': {'accessToken': 'x'},
        }),
        // FormatException de data malformada.
        FakeResponse.json(200, {
          'success': true,
          'data': {..._sessaoJson(), 'accessTokenExpiraEm': 'nao-e-data'},
        }),
        FakeResponse.text(200, '<html>ok</html>', contentType: 'text/html'),
        FakeResponse.text(200, ''),
      ]) {
        final adapter = FakeHttpAdapter({
          'POST auth/login': [resposta],
        });
        final e = await _falha(
          _api(adapter).login(
            cpf: '00000000000',
            senha: 'senha-fake',
            instalacaoId: 'i',
            device: _device,
          ),
        );
        expect(e.code, AppErrorCode.erroInterno);
        expect(e.statusCode, 200);
      }
    });

    test('429_texto_puro_vira_muitasRequisicoes', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/login': [FakeResponse.text(429, 'Too Many Requests')],
      });
      final e = await _falha(
        _api(adapter).login(
          cpf: '00000000000',
          senha: 'senha-fake',
          instalacaoId: 'i',
          device: _device,
        ),
      );
      expect(e.code, AppErrorCode.muitasRequisicoes);
    });
  });

  group('AuthApi.refresh', () {
    test('envia_refreshToken_e_instalacaoId_e_devolve_sessao', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/refresh': [
          FakeResponse.json(200, {'success': true, 'data': _sessaoJson()}),
        ],
      });
      final sessao = await _api(adapter)
          .refresh(refreshToken: 'refresh-antigo', instalacaoId: 'inst-fake');
      expect(sessao.accessToken, 'access-fake');
      final req = adapter.requestsFor('POST auth/refresh').single;
      expect(req.data, <String, Object?>{
        'refreshToken': 'refresh-antigo',
        'instalacaoId': 'inst-fake',
      });
      expect(req.extra['skipAuth'], isTrue);
    });

    test('401_SESSAO_INVALIDA_vira_sessaoInvalida', () async {
      final adapter = FakeHttpAdapter({
        'POST auth/refresh': [
          FakeResponse.json(401, {
            'success': false,
            'code': 'SESSAO_INVALIDA',
            'message': 'x',
          }),
        ],
      });
      final e = await _falha(
        _api(adapter).refresh(refreshToken: 'r', instalacaoId: 'i'),
      );
      expect(e.code, AppErrorCode.sessaoInvalida);
    });
  });

  group('decodeBody', () {
    Response<dynamic> r(Object? data, String? contentType) => Response<dynamic>(
      requestOptions: RequestOptions(path: 'x'),
      data: data,
      headers: Headers.fromMap({
        if (contentType != null) Headers.contentTypeHeader: [contentType],
      }),
    );

    test('json_so_quando_content_type_e_json', () {
      expect(decodeBody(r('{"a":1}', 'application/json; charset=utf-8')), {
        'a': 1,
      });
      expect(decodeBody(r('{"a":1}', 'text/plain')), '{"a":1}');
      expect(decodeBody(r('<html/>', 'text/html')), '<html/>');
    });

    test('json_invalido_ou_vazio_nao_lanca', () {
      expect(decodeBody(r('{quebrado', 'application/json')), '{quebrado');
      expect(decodeBody(r('', 'application/json')), isNull);
      expect(decodeBody(r(null, 'application/json')), isNull);
    });
  });
}
