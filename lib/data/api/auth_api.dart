import 'package:dio/dio.dart';

import '../../core/errors/error_mapper.dart';
import '../models/sessao.dart';
import '../storage/device_info.dart';
import 'auth_interceptor.dart';
import 'dio_factory.dart';

/// Login e refresh. Usa um Dio SEM interceptor de autenticação
/// (`buildRawDio`). Lança `AppException` já mapeada.
class AuthApi {
  AuthApi(this._dio);

  final Dio _dio;

  Future<SessaoApp> login({
    required String cpf,
    required String senha,
    required String instalacaoId,
    required DeviceDescriptor device,
  }) => _postar('auth/login', <String, Object?>{
    'cpf': cpf,
    'senha': senha,
    'instalacaoId': instalacaoId,
    'plataforma': device.plataforma,
    'versaoApp': device.versaoApp,
    if (device.modelo != null) 'modelo': device.modelo,
  });

  Future<SessaoApp> refresh({
    required String refreshToken,
    required String instalacaoId,
  }) => _postar('auth/refresh', <String, Object?>{
    'refreshToken': refreshToken,
    'instalacaoId': instalacaoId,
  });

  Future<SessaoApp> _postar(String caminho, Map<String, Object?> corpo) async {
    final Response<dynamic> resposta;
    try {
      resposta = await _dio.post<dynamic>(
        caminho,
        data: corpo,
        options: Options(
          extra: <String, dynamic>{AuthInterceptor.skipAuthKey: true},
        ),
      );
    } on DioException catch (e) {
      throw appExceptionOf(e);
    }

    final status = resposta.statusCode;
    final conteudo = decodeBody(resposta);
    if (status == null || status < 200 || status > 299) {
      throw mapError(statusCode: status, body: conteudo);
    }
    try {
      final data = unwrapData(conteudo);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return SessaoApp.fromJson(data);
    } on FormatException {
      throw respostaInvalida(statusCode: status);
    } on TypeError {
      throw respostaInvalida(statusCode: status);
    }
  }
}
