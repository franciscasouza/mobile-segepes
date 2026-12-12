import 'package:dio/dio.dart';

import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../models/sessao.dart';
import 'dio_factory.dart';

/// Rotas autenticadas de sessão (`me`, `auth/trocar-senha`, `auth/contexto`,
/// `auth/logout`) sobre o Dio autenticado (`buildAuthedDio`).
///
/// Lança sempre [AppException]. Respostas fora de 2xx chegam como `Response`
/// (mapeadas aqui); só falha de transporte e o resultado final de
/// autenticação chegam como `DioException` (lidos por [appExceptionOf]).
/// Não escreve em log e não coloca dados do servidor em mensagens.
class MeApi {
  MeApi(this._dio);

  final Dio _dio;

  Future<MeApp> me() => _enviar('GET', 'me', null, MeApp.fromJson);

  Future<SessaoApp> trocarSenha({
    required String senhaAtual,
    required String novaSenha,
    required String confirmarSenha,
  }) => _enviar('POST', 'auth/trocar-senha', <String, Object?>{
    'senhaAtual': senhaAtual,
    'novaSenha': novaSenha,
    'confirmarSenha': confirmarSenha,
  }, SessaoApp.fromJson);

  /// Corpo montado à mão com só `instituicaoId` e `perfil`: nunca
  /// `ContextoApp.toJson()` (leva `nomeInstituicao`) e nunca um perfil
  /// desconhecido.
  Future<SessaoApp> trocarContexto(ContextoApp contexto) {
    if (contexto.perfil == PerfilApp.desconhecido) {
      return Future<SessaoApp>.error(
        const AppException(
          code: AppErrorCode.requisicaoInvalida,
          message: 'Este perfil não está disponível no app.',
        ),
      );
    }
    return _enviar('POST', 'auth/contexto', <String, Object?>{
      'instituicaoId': contexto.instituicaoId,
      'perfil': contexto.perfil.valorApi,
    }, SessaoApp.fromJson);
  }

  /// `204` sem corpo.
  Future<void> logout() async {
    await _chamar('POST', 'auth/logout', null);
  }

  Future<T> _enviar<T>(
    String metodo,
    String caminho,
    Map<String, Object?>? corpo,
    T Function(Map<String, dynamic>) converter,
  ) async {
    final resposta = await _chamar(metodo, caminho, corpo);
    final status = resposta.statusCode;
    try {
      final data = unwrapData(decodeBody(resposta));
      if (data is! Map<String, dynamic>) throw const FormatException();
      return converter(data);
    } on FormatException {
      throw respostaInvalida(statusCode: status);
    } on TypeError {
      throw respostaInvalida(statusCode: status);
    }
  }

  /// Faz a chamada e garante 2xx; qualquer outra coisa vira [AppException].
  Future<Response<dynamic>> _chamar(
    String metodo,
    String caminho,
    Map<String, Object?>? corpo,
  ) async {
    final Response<dynamic> resposta;
    try {
      resposta = await _dio.request<dynamic>(
        caminho,
        data: corpo,
        options: Options(method: metodo),
      );
    } on DioException catch (e) {
      throw appExceptionOf(e);
    }
    final status = resposta.statusCode;
    if (status == null || status < 200 || status > 299) {
      throw mapError(statusCode: status, body: decodeBody(resposta));
    }
    return resposta;
  }
}
