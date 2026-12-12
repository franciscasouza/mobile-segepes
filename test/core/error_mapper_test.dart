import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/config/env.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/errors/error_mapper.dart';

Map<String, Object?> erro(
  String code, [
  String message = 'Texto do servidor.',
]) => {'success': false, 'code': code, 'message': message};

void main() {
  group('Env', () {
    test('URL padrão da API, sem barra final', () {
      expect(Env.apiBaseUrl, 'https://segepes.com.br/api/app/v1');
      expect(Env.apiBaseUrl.endsWith('/'), isFalse);
    });
  });

  group('mapError 401', () {
    test('NAO_AUTENTICADO', () {
      final e = mapError(statusCode: 401, body: erro('NAO_AUTENTICADO'));
      expect(e.code, AppErrorCode.naoAutenticado);
      expect(e.statusCode, 401);
      expect(e.rawCode, 'NAO_AUTENTICADO');
      expect(e.message, 'Texto do servidor.');
    });

    test('SESSAO_INVALIDA', () {
      final e = mapError(statusCode: 401, body: erro('SESSAO_INVALIDA'));
      expect(e.code, AppErrorCode.sessaoInvalida);
      expect(e.statusCode, 401);
      expect(e.message, 'Texto do servidor.');
    });

    test('SESSAO_INVALIDA sem message usa o texto do app', () {
      final e = mapError(
        statusCode: 401,
        body: {'success': false, 'code': 'SESSAO_INVALIDA'},
      );
      expect(e.code, AppErrorCode.sessaoInvalida);
      expect(e.message, 'Sua sessão expirou. Entre novamente.');
    });

    test('corpo JSON em texto (String) em 401 tem o code decodificado', () {
      final e = mapError(
        statusCode: 401,
        body: '{"success":false,"code":"SESSAO_INVALIDA","message":"Entre de novo."}',
      );
      expect(e.code, AppErrorCode.sessaoInvalida);
      expect(e.rawCode, 'SESSAO_INVALIDA');
      expect(e.statusCode, 401);
      expect(e.message, 'Entre de novo.');
    });

    test('Map sem code em 401 é não autenticado com texto do app', () {
      final e = mapError(statusCode: 401, body: {'success': false});
      expect(e.code, AppErrorCode.naoAutenticado);
      expect(e.statusCode, 401);
      expect(e.rawCode, isNull);
      expect(e.message, 'Sessão não autenticada. Entre novamente.');
    });

    test('CREDENCIAIS_INVALIDAS mantém a message do servidor', () {
      final e = mapError(
        statusCode: 401,
        body: erro('CREDENCIAIS_INVALIDAS', 'CPF ou senha inválidos.'),
      );
      expect(e.code, AppErrorCode.credenciaisInvalidas);
      expect(e.statusCode, 401);
      expect(e.message, 'CPF ou senha inválidos.');
    });

    test('401 sem corpo JSON é não autenticado (um refresh resolve)', () {
      final e = mapError(statusCode: 401, body: '');
      expect(e.code, AppErrorCode.naoAutenticado);
      expect(e.statusCode, 401);
      expect(e.rawCode, isNull);
      expect(e.message, 'Sessão não autenticada. Entre novamente.');
    });
  });

  group('mapError 403', () {
    test('SEM_PERMISSAO', () {
      final e = mapError(statusCode: 403, body: erro('SEM_PERMISSAO'));
      expect(e.code, AppErrorCode.semPermissao);
      expect(e.statusCode, 403);
      expect(e.message, 'Texto do servidor.');
    });

    test('Map sem code em 403 é sem permissão com texto do app', () {
      final e = mapError(statusCode: 403, body: {'success': false});
      expect(e.code, AppErrorCode.semPermissao);
      expect(e.statusCode, 403);
      expect(e.rawCode, isNull);
      expect(e.message, 'Você não tem permissão para esta ação.');
    });

    test('PERFIL_NAO_DISPONIVEL_NO_APP mostra a message do servidor', () {
      final e = mapError(
        statusCode: 403,
        body: erro('PERFIL_NAO_DISPONIVEL_NO_APP', 'Acesso só para alunos.'),
      );
      expect(e.code, AppErrorCode.perfilNaoDisponivel);
      expect(e.statusCode, 403);
      expect(e.message, 'Acesso só para alunos.');
    });

    test('SENHA_TROCA_OBRIGATORIA', () {
      final e = mapError(
        statusCode: 403,
        body: erro('SENHA_TROCA_OBRIGATORIA'),
      );
      expect(e.code, AppErrorCode.senhaTrocaObrigatoria);
      expect(e.statusCode, 403);
      expect(e.message, 'Texto do servidor.');
    });
  });

  group('mapError 400', () {
    test('REQUISICAO_INVALIDA mantém a message do servidor', () {
      final e = mapError(
        statusCode: 400,
        body: erro('REQUISICAO_INVALIDA', 'Parâmetro alunoTurmaId inválido.'),
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.statusCode, 400);
      expect(e.message, 'Parâmetro alunoTurmaId inválido.');
    });

    test('ProblemDetails do MVC (sem code) é requisição inválida genérica', () {
      final e = mapError(
        statusCode: 400,
        body: {
          'type': 'https://tools.ietf.org/html/rfc9110#section-15.5.1',
          'title': 'One or more validation errors occurred.',
          'status': 400,
          'errors': {
            'cpf': ['The cpf field is required.'],
          },
        },
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.statusCode, 400);
      expect(e.message, 'Requisição inválida.');
      expect(e.rawCode, isNull);
    });

    test('REQUISICAO_INVALIDA com message vazia cai no texto genérico', () {
      final e = mapError(
        statusCode: 400,
        body: erro('REQUISICAO_INVALIDA', ' '),
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.statusCode, 400);
      expect(e.message, 'Requisição inválida.');
    });

    test('code que não é texto (123) é ignorado; message do servidor vale', () {
      final e = mapError(
        statusCode: 400,
        body: {'success': false, 'code': 123, 'message': 'Dado inválido.'},
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.statusCode, 400);
      expect(e.rawCode, isNull);
      expect(e.message, 'Dado inválido.');
    });
  });

  group('mapError 404', () {
    for (final code in [
      'NAO_ENCONTRADO',
      'DISPOSITIVO_NAO_ENCONTRADO',
      'NOTIFICACAO_NAO_ENCONTRADA',
    ]) {
      test(code, () {
        final e = mapError(statusCode: 404, body: erro(code));
        expect(e.code, AppErrorCode.naoEncontrado);
        expect(e.statusCode, 404);
        expect(e.rawCode, code);
        // O texto do servidor não vaza: vale o texto do app.
        expect(e.message, 'Este item não existe mais.');
        expect(e.message, isNot('Texto do servidor.'));
      });
    }

    test('404 com corpo HTML também é não encontrado', () {
      final e = mapError(statusCode: 404, body: '<html>nope</html>');
      expect(e.code, AppErrorCode.naoEncontrado);
      expect(e.statusCode, 404);
      expect(e.message, 'Este item não existe mais.');
    });
  });

  group('mapError 429', () {
    test('corpo em texto puro, sem tentar ler JSON', () {
      final e = mapError(
        statusCode: 429,
        body: 'Muitas requisições. Por favor, aguarde um momento.',
      );
      expect(e.code, AppErrorCode.muitasRequisicoes);
      expect(e.statusCode, 429);
      expect(e.rawCode, isNull);
      expect(
        e.message,
        'Muitas tentativas em pouco tempo. Aguarde um momento e tente novamente.',
      );
    });

    test('429 com corpo nulo ou mapa inesperado também funciona', () {
      const texto =
          'Muitas tentativas em pouco tempo. Aguarde um momento e tente novamente.';
      final a = mapError(statusCode: 429);
      expect(a.code, AppErrorCode.muitasRequisicoes);
      expect(a.statusCode, 429);
      expect(a.message, texto);
      final b = mapError(statusCode: 429, body: erro('SESSAO_INVALIDA'));
      expect(b.code, AppErrorCode.muitasRequisicoes);
      expect(b.statusCode, 429);
      expect(b.message, texto);
    });
  });

  group('mapError 503 / 5xx', () {
    test('MANUTENCAO com message vazia usa o texto do app', () {
      final e = mapError(statusCode: 503, body: erro('MANUTENCAO', ''));
      expect(e.code, AppErrorCode.manutencao);
      expect(e.statusCode, 503);
      expect(e.message, 'Sistema em manutenção. Tente novamente mais tarde.');
    });

    test('MANUTENCAO com message só de espaços usa o texto do app', () {
      final e = mapError(statusCode: 503, body: erro('MANUTENCAO', '   '));
      expect(e.message, 'Sistema em manutenção. Tente novamente mais tarde.');
    });

    test('MANUTENCAO com texto mantém o texto', () {
      final e = mapError(
        statusCode: 503,
        body: erro('MANUTENCAO', 'Voltamos às 18h.'),
      );
      expect(e.code, AppErrorCode.manutencao);
      expect(e.message, 'Voltamos às 18h.');
    });

    test('ERRO_INTERNO', () {
      final e = mapError(statusCode: 500, body: erro('ERRO_INTERNO'));
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.statusCode, 500);
      expect(e.rawCode, 'ERRO_INTERNO');
      // O texto do servidor não vaza: vale o texto genérico do app.
      expect(e.message, 'Algo deu errado do nosso lado. Tente novamente.');
      expect(e.message, isNot('Texto do servidor.'));
    });

    test('Map sem code em 500 é erro interno com texto do app', () {
      final e = mapError(statusCode: 500, body: {'success': false});
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.statusCode, 500);
      expect(e.rawCode, isNull);
      expect(e.message, 'Algo deu errado do nosso lado. Tente novamente.');
    });

    test('502 com corpo HTML é erro interno', () {
      final e = mapError(statusCode: 502, body: '<html>Bad Gateway</html>');
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.statusCode, 502);
      expect(e.message, 'Algo deu errado do nosso lado. Tente novamente.');
    });

    test('502 com corpo nulo é erro interno', () {
      final e = mapError(statusCode: 502, body: null);
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.statusCode, 502);
      expect(e.message, 'Algo deu errado do nosso lado. Tente novamente.');
    });

    test('503 de proxy (HTML, sem code) é erro interno', () {
      final e = mapError(statusCode: 503, body: '<html/>');
      expect(e.code, AppErrorCode.erroInterno);
      expect(e.statusCode, 503);
      expect(e.message, 'Algo deu errado do nosso lado. Tente novamente.');
    });

    test('503 MANUTENCAO em JSON de texto (String) é manutenção', () {
      final e = mapError(
        statusCode: 503,
        body: '{"success":false,"code":"MANUTENCAO","message":""}',
      );
      expect(e.code, AppErrorCode.manutencao);
      expect(e.statusCode, 503);
      expect(e.rawCode, 'MANUTENCAO');
      expect(e.message, 'Sistema em manutenção. Tente novamente mais tarde.');
    });
  });

  group('mapError demais casos', () {
    test('status desconhecido com corpo HTML é desconhecido', () {
      final e = mapError(statusCode: 418, body: '<html>teapot</html>');
      expect(e.code, AppErrorCode.desconhecido);
      expect(e.statusCode, 418);
      expect(
        e.message,
        'Não foi possível concluir a operação. Tente novamente.',
      );
    });

    test('sem status e sem falha de transporte é desconhecido', () {
      final e = mapError();
      expect(e.code, AppErrorCode.desconhecido);
      expect(e.statusCode, isNull);
      expect(
        e.message,
        'Não foi possível concluir a operação. Tente novamente.',
      );
    });

    test('falha de transporte é offline', () {
      final e = mapError(transportFailure: true);
      expect(e.code, AppErrorCode.offline);
      expect(e.statusCode, isNull);
      expect(
        e.message,
        'Sem conexão. Verifique sua internet e tente novamente.',
      );
    });

    test('corpo JSON em texto (String) também é lido', () {
      final e = mapError(
        statusCode: 400,
        body: '{"success":false,"code":"REQUISICAO_INVALIDA","message":"Senha fraca."}',
      );
      expect(e.code, AppErrorCode.requisicaoInvalida);
      expect(e.statusCode, 400);
      expect(e.message, 'Senha fraca.');
    });

    test('toString não expõe a message nem o corpo', () {
      final e = mapError(
        statusCode: 400,
        body: erro('REQUISICAO_INVALIDA', 'segredo'),
      );
      expect(e.toString(), isNot(contains('segredo')));
    });
  });

  group('podeUsarCache', () {
    test('true só para offline, erroInterno e manutencao', () {
      const permitidos = {
        AppErrorCode.offline,
        AppErrorCode.erroInterno,
        AppErrorCode.manutencao,
      };
      for (final c in AppErrorCode.values) {
        final e = AppException(code: c, message: 'x');
        expect(e.podeUsarCache, permitidos.contains(c), reason: c.name);
      }
    });

    test('404 e demais 4xx nunca usam cache', () {
      for (final s in [400, 401, 403, 404, 429]) {
        expect(
          mapError(statusCode: s, body: erro('X')).podeUsarCache,
          isFalse,
          reason: '$s',
        );
      }
    });
  });

  group('unwrapData', () {
    test('devolve o conteúdo de data (mapa)', () {
      final data = unwrapData({
        'success': true,
        'message': null,
        'data': {'quantidade': 3},
        'errors': null,
      });
      expect(data, {'quantidade': 3});
    });

    test('devolve a lista quando data é lista', () {
      expect(
        unwrapData({
          'success': true,
          'data': [1, 2],
        }),
        [1, 2],
      );
    });

    test('lê data de um envelope em JSON de texto (String)', () {
      expect(unwrapData('{"success":true,"data":{"quantidade":3}}'), {
        'quantidade': 3,
      });
      expect(unwrapData('{"success":true,"data":[1,2]}'), [1, 2]);
    });

    test('data nulo, corpo ausente ou fora do envelope dá null', () {
      expect(unwrapData({'success': true, 'data': null}), isNull);
      expect(unwrapData(null), isNull);
      expect(unwrapData('texto'), isNull);
      expect(unwrapData([1]), isNull);
    });
  });
}
