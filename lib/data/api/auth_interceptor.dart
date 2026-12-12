import 'dart:async';

import 'package:dio/dio.dart';

import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../models/sessao.dart';
import '../storage/session_store.dart';
import 'dio_factory.dart';

typedef RefreshFn = Future<SessaoApp> Function(
  String refreshToken,
  String instalacaoId,
);

Future<void> defaultRefreshDelay(Duration d) => Future<void>.delayed(d);

/// Autenticação das chamadas do app.
///
/// - Põe `Authorization: Bearer` com o access token da sessão guardada.
/// - `401 NAO_AUTENTICADO`: UM refresh compartilhado por todas as requisições
///   concorrentes (single-flight); o novo par de tokens é salvo ANTES de
///   qualquer repetição; cada requisição é repetida UMA vez com o token novo.
/// - `401 SESSAO_INVALIDA` (qualquer rota) ou novo `401` após a repetição:
///   apaga a sessão, avisa [onSessionExpired] uma vez e rejeita com
///   `sessaoInvalida`. Nunca entra em laço.
/// - Falha de transporte no refresh: uma nova tentativa com o MESMO refresh
///   token, depois de [delay]; se falhar de novo, `offline` sem apagar a
///   sessão. `5xx`, `429` e `503` no refresh também mantêm a sessão.
///
/// Respostas fora de 2xx não tratadas aqui seguem como [Response] para o
/// chamador mapear. Rejeições deste interceptor são [DioException] com
/// `error` = [AppException].
///
/// Não escreve em log e não coloca tokens em mensagens.
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this._sessions,
    required this._refresh,
    required this._onSessionExpired,
    Dio? retryDio,
    this._delay = defaultRefreshDelay,
    this._refreshRetryDelay = const Duration(seconds: 2),
  }) : _retryDio = retryDio ?? Dio();

  /// `options.extra`: a requisição não usa nem dispara autenticação
  /// (login, refresh).
  static const skipAuthKey = 'skipAuth';

  /// `options.extra`: a requisição já foi repetida uma vez.
  static const retriedKey = 'retried';

  final SessionStore _sessions;
  final RefreshFn _refresh;
  final void Function() _onSessionExpired;
  final Dio _retryDio;
  final Future<void> Function(Duration) _delay;
  final Duration _refreshRetryDelay;

  Future<SessaoApp>? _refreshEmAndamento;
  Future<void>? _expirando;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_skipAuth(options)) {
      try {
        final sessao = await _sessions.load();
        if (sessao != null) {
          options.headers['Authorization'] = 'Bearer ${sessao.accessToken}';
        }
      } catch (_) {
        // Sem sessão legível: segue sem header; o servidor responde 401.
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    Object resultado;
    try {
      resultado = await _processar(response);
    } catch (_) {
      resultado = _rejeicao(
        response.requestOptions,
        response,
        respostaInvalida(statusCode: response.statusCode),
      );
    }
    if (resultado is DioException) {
      handler.reject(resultado);
    } else {
      handler.next(resultado as Response<dynamic>);
    }
  }

  /// Devolve a [Response] a seguir ou o [DioException] a rejeitar.
  Future<Object> _processar(Response<dynamic> response) async {
    final options = response.requestOptions;
    if (response.statusCode != 401 || _skipAuth(options)) return response;

    final erro = mapError(statusCode: 401, body: decodeBody(response));
    if (erro.code == AppErrorCode.sessaoInvalida) {
      await _expirar();
      return _rejeicao(options, response, erro);
    }
    if (erro.code != AppErrorCode.naoAutenticado) return response;

    final enviado = _bearer(options);
    // Enviada sem sessão: não há o que renovar; o chamador mapeia o 401.
    if (enviado == null) return response;

    if (options.extra[retriedKey] == true) {
      await _expirar();
      return _rejeicao(options, response, _sessaoInvalida());
    }

    try {
      final token = await _tokenParaRepetir(enviado);
      final repetida = await _repetir(options, token);
      if (repetida.statusCode == 401) {
        await _expirar();
        return _rejeicao(options, repetida, _sessaoInvalida());
      }
      return repetida;
    } on AppException catch (e) {
      return _rejeicao(options, response, e);
    } on DioException catch (e) {
      return mapTransportError(e);
    }
  }

  /// Token a usar na repetição, depois de garantir que o par novo foi salvo.
  Future<String> _tokenParaRepetir(String enviado) async {
    var voo = _refreshEmAndamento;
    if (voo == null) {
      final atual = await _sessions.load();
      if (atual == null) throw _sessaoInvalida();
      // Outra requisição já renovou enquanto esta esperava a resposta.
      if (atual.accessToken != enviado) return atual.accessToken;
      voo = _refreshEmAndamento ??= _renovar(enviado).whenComplete(() {
        _refreshEmAndamento = null;
      });
    }
    final nova = await voo;
    return nova.accessToken;
  }

  /// Um único refresh. [enviado] é o access token que levou o 401.
  Future<SessaoApp> _renovar(String enviado) async {
    try {
      final sessao = await _sessions.load();
      if (sessao == null) throw _sessaoInvalida();
      // Já renovada por outro caminho: nada a fazer.
      if (sessao.accessToken != enviado) return sessao;
      final instalacaoId = await _sessions.instalacaoId();

      AppException? ultima;
      for (var tentativa = 0; tentativa < 2; tentativa++) {
        if (tentativa > 0) await _delay(_refreshRetryDelay);
        try {
          final nova = await _refresh(sessao.refreshToken, instalacaoId);
          // Salva o par novo ANTES de qualquer repetição.
          await _sessions.save(nova);
          return nova;
        } on AppException catch (e) {
          if (e.code == AppErrorCode.sessaoInvalida ||
              e.code == AppErrorCode.credenciaisInvalidas) {
            await _expirar();
            throw _sessaoInvalida();
          }
          if (e.code != AppErrorCode.offline) rethrow;
          ultima = e;
        }
      }
      throw ultima!;
    } on AppException {
      rethrow;
    } catch (_) {
      throw respostaInvalida();
    }
  }

  Future<Response<dynamic>> _repetir(RequestOptions options, String token) {
    final headers = Map<String, dynamic>.of(options.headers)
      ..['Authorization'] = 'Bearer $token';
    final copia = options.copyWith(
      headers: headers,
      extra: <String, dynamic>{...options.extra, retriedKey: true},
    );
    return _retryDio.fetch<dynamic>(copia);
  }

  /// Apaga a sessão e avisa [_onSessionExpired] uma única vez, mesmo com
  /// várias requisições falhando juntas.
  Future<void> _expirar() =>
      _expirando ??= _apagarEAvisar().whenComplete(() => _expirando = null);

  Future<void> _apagarEAvisar() async {
    final sessao = await _sessions.load();
    if (sessao == null) return;
    await _sessions.clear();
    _onSessionExpired();
  }

  AppException _sessaoInvalida() => mapError(
    statusCode: 401,
    body: const <String, Object?>{'code': 'SESSAO_INVALIDA'},
  );

  DioException _rejeicao(
    RequestOptions options,
    Response<dynamic>? response,
    AppException erro,
  ) => DioException(
    requestOptions: options,
    response: response,
    type: DioExceptionType.badResponse,
    error: erro,
  );

  bool _skipAuth(RequestOptions options) => options.extra[skipAuthKey] == true;

  String? _bearer(RequestOptions options) {
    final valor = options.headers['Authorization'];
    if (valor is String && valor.startsWith('Bearer ')) {
      return valor.substring(7);
    }
    return null;
  }
}
