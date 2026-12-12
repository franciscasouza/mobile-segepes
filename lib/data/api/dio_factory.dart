import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../storage/session_store.dart';
import 'auth_interceptor.dart';

const _connectTimeout = Duration(seconds: 20);
const _receiveTimeout = Duration(seconds: 30);

/// Decodifica o corpo de [r]: JSON decodificado quando o `content-type` é
/// JSON (e o texto é JSON válido); senão devolve o texto cru (HTML, `429` em
/// texto puro...). Nunca lança e nunca devolve bytes.
///
/// O resultado serve direto a `unwrapData` e `mapError`.
Object? decodeBody(Response<dynamic> r) {
  final data = r.data;
  if (data == null) return null;
  if (data is Map) return data as Object;
  final String text;
  if (data is String) {
    text = data;
  } else if (data is Uint8List || data is List<int>) {
    // Antes do caso "lista": o corpo de `ResponseType.bytes` é uma lista de
    // inteiros e precisa ser decodificado como texto.
    text = utf8.decode(data as List<int>, allowMalformed: true);
  } else if (data is List) {
    return data as Object;
  } else {
    return null;
  }
  final contentType = r.headers.value(Headers.contentTypeHeader) ?? '';
  if (!contentType.toLowerCase().contains('json')) return text;
  if (text.trim().isEmpty) return null;
  try {
    return jsonDecode(text) as Object?;
  } on FormatException {
    return text;
  }
}

/// Erro de "resposta inválida": o servidor respondeu 2xx mas o corpo não tem
/// o formato esperado. Mensagem fixa, sem dado do servidor.
AppException respostaInvalida({int? statusCode}) => AppException(
  code: AppErrorCode.erroInterno,
  statusCode: statusCode,
  message: 'Resposta inesperada do servidor. Tente novamente.',
);

/// Extrai a [AppException] de um erro lançado pelo Dio configurado aqui.
/// Qualquer outra coisa vira um erro genérico (`desconhecido`) ou, para
/// falha de transporte, `offline`.
AppException appExceptionOf(Object error) {
  if (error is AppException) return error;
  if (error is DioException) {
    final inner = error.error;
    if (inner is AppException) return inner;
    if (_isTransportFailure(error)) {
      return mapError(transportFailure: true);
    }
    final response = error.response;
    if (response != null) {
      return mapError(
        statusCode: response.statusCode,
        body: decodeBody(response),
      );
    }
  }
  return mapError();
}

bool _isTransportFailure(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
      return true;
    case DioExceptionType.unknown:
      return e.error is SocketException || e.error is HandshakeException;
    case DioExceptionType.badCertificate:
    case DioExceptionType.transformTimeout:
    case DioExceptionType.badResponse:
    case DioExceptionType.cancel:
      return false;
  }
}

/// Converte falhas de transporte (conexão, timeout) em um [DioException] cujo
/// `error` é `AppException(offline)`. Idempotente.
DioException mapTransportError(DioException e) {
  if (e.error is AppException || !_isTransportFailure(e)) return e;
  return DioException(
    requestOptions: e.requestOptions,
    type: e.type,
    error: mapError(transportFailure: true),
    stackTrace: e.stackTrace,
  );
}

/// Faz toda falha de transporte chegar como `AppException(offline)`.
class TransportErrorInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) =>
      handler.next(mapTransportError(err));
}

/// O Dio junta `baseUrl` + caminho por concatenação: garante uma barra final
/// para que caminhos relativos (`auth/login`) funcionem.
String _normalizeBase(String baseUrl) =>
    baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';

BaseOptions _baseOptions(String baseUrl) => BaseOptions(
  baseUrl: _normalizeBase(baseUrl),
  connectTimeout: _connectTimeout,
  receiveTimeout: _receiveTimeout,
  responseType: ResponseType.plain,
  // Qualquer status chega como resposta: o mapeamento de erros é nosso.
  validateStatus: (_) => true,
  headers: <String, dynamic>{'Accept': 'application/json'},
);

/// Dio sem autenticação (login e refresh).
Dio buildRawDio({required String baseUrl, HttpClientAdapter? adapter}) {
  final dio = Dio(_baseOptions(baseUrl));
  if (adapter != null) dio.httpClientAdapter = adapter;
  dio.interceptors.add(TransportErrorInterceptor());
  return dio;
}

/// Dio das chamadas autenticadas: Bearer da sessão guardada e refresh
/// serializado em `401 NAO_AUTENTICADO`. [onSenhaTrocaObrigatoria] é avisado
/// (uma vez por sessão) quando o servidor exige trocar a senha no meio dela.
///
/// Respostas fora de 2xx chegam como [Response] (use `decodeBody` + `mapError`),
/// exceto o resultado terminal de autenticação e falhas de transporte, que são
/// rejeitados como [DioException] com `error` = [AppException] (use
/// [appExceptionOf]).
Dio buildAuthedDio({
  required String baseUrl,
  required SessionStore sessions,
  required RefreshFn refresh,
  required void Function() onSessionExpired,
  void Function()? onSenhaTrocaObrigatoria,
  HttpClientAdapter? adapter,
  Future<void> Function(Duration)? delay,
}) {
  final retryDio = buildRawDio(baseUrl: baseUrl, adapter: adapter);
  final dio = Dio(_baseOptions(baseUrl));
  if (adapter != null) dio.httpClientAdapter = adapter;
  dio.interceptors
    ..add(TransportErrorInterceptor())
    ..add(
      AuthInterceptor(
        sessions: sessions,
        refresh: refresh,
        onSessionExpired: onSessionExpired,
        onSenhaTrocaObrigatoria: onSenhaTrocaObrigatoria,
        retryDio: retryDio,
        delay: delay ?? defaultRefreshDelay,
      ),
    );
  return dio;
}
