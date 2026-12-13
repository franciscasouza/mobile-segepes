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
/// - `401 SESSAO_INVALIDA` (qualquer rota), qualquer `401` do refresh ou novo
///   `401` após a repetição: apaga a sessão, avisa [onSessionExpired] uma vez
///   e rejeita com `sessaoInvalida`. Nunca entra em laço.
/// - Guarda de sessão: só apaga a sessão guardada, repete com o token
///   guardado ou salva um refresh quando a sessão guardada é a MESMA que a
///   requisição usou (o mesmo token ou um sucessor emitido por este
///   interceptor). Um `401` tardio de uma sessão anterior (logout seguido de
///   novo login) é rejeitado com `cancelado` (silencioso), sem tocar na
///   sessão nova e sem usar o token dela.
/// - `403 SENHA_TROCA_OBRIGATORIA` (sessão em que o servidor passou a exigir
///   a troca de senha), inclusive na repetição depois de um refresh: avisa
///   [onSenhaTrocaObrigatoria] uma vez por access token, só se a sessão
///   guardada ainda é a da requisição, e entrega o `403` ao chamador, como as
///   demais respostas.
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
    this._onSenhaTrocaObrigatoria,
    required this._retryDio,
    this._delay = defaultRefreshDelay,
    this._refreshRetryDelay = const Duration(seconds: 2),
  });

  /// `options.extra`: a requisição não usa nem dispara autenticação
  /// (login, refresh).
  static const skipAuthKey = 'skipAuth';

  /// `options.extra`: a requisição já foi repetida uma vez.
  static const retriedKey = 'retried';

  /// Quantos pares "token -> sucessor" lembrar (bastam poucos: só importam
  /// requisições em voo durante um refresh).
  static const _maxSucessores = 8;

  final SessionStore _sessions;
  final RefreshFn _refresh;
  final void Function() _onSessionExpired;
  final void Function()? _onSenhaTrocaObrigatoria;

  /// Access token do último aviso de senha obrigatória: várias requisições
  /// recusadas juntas avisam uma vez; uma sessão nova (token novo) avisa de
  /// novo.
  String? _senhaTrocaAvisadaPara;

  /// Dio SEM este interceptor (repetições não passam de novo por aqui).
  final Dio _retryDio;
  final Future<void> Function(Duration) _delay;
  final Duration _refreshRetryDelay;

  Future<SessaoApp>? _refreshEmAndamento;

  /// Serializa as expirações: cada uma confere a sessão guardada depois da
  /// anterior terminar (a segunda já a encontra apagada e não avisa de novo).
  Future<void> _filaExpiracao = Future<void>.value();

  /// Access token enviado -> access token que o substituiu num refresh feito
  /// aqui. Define o que é "a mesma sessão".
  final Map<String, String> _sucessores = <String, String>{};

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
    if (_skipAuth(options)) return response;
    if (response.statusCode == 403) {
      await _avisarSeSenhaTroca(response);
      return response;
    }
    if (response.statusCode != 401) return response;

    final erro = mapError(statusCode: 401, body: decodeBody(response));
    final enviado = _bearer(options);
    if (erro.code == AppErrorCode.sessaoInvalida) {
      return _rejeicao(options, response, await _expirar(enviado, erro));
    }
    if (erro.code != AppErrorCode.naoAutenticado) return response;

    // Enviada sem sessão: não há o que renovar; o chamador mapeia o 401.
    if (enviado == null) return response;

    // Salvaguarda: as repetições usam [_retryDio], que não tem este
    // interceptor, então uma resposta repetida não deveria chegar aqui.
    if (options.extra[retriedKey] == true) {
      return _rejeicao(
        options,
        response,
        await _expirar(enviado, _sessaoInvalida()),
      );
    }

    try {
      final token = await _tokenParaRepetir(enviado);
      final repetida = await _repetir(options, token);
      if (repetida.statusCode == 401) {
        return _rejeicao(
          options,
          repetida,
          await _expirar(token, _sessaoInvalida()),
        );
      }
      // As repetições (pelo refresh ou pelo atalho do sucessor) não passam de
      // novo por aqui: o token renovado é o primeiro que pode trazer a marca
      // de troca de senha, então o 403 dele também avisa.
      if (repetida.statusCode == 403) await _avisarSeSenhaTroca(repetida);
      return repetida;
    } on AppException catch (e) {
      return _rejeicao(options, response, e);
    } on DioException catch (e) {
      return mapTransportError(e);
    }
  }

  /// Avisa [_onSenhaTrocaObrigatoria] uma vez por access token, e só se a
  /// sessão guardada ainda é a da requisição (um 403 tardio de uma sessão
  /// anterior não manda o usuário novo para a troca de senha).
  Future<void> _avisarSeSenhaTroca(Response<dynamic> response) async {
    final erro = mapError(statusCode: 403, body: decodeBody(response));
    if (erro.code != AppErrorCode.senhaTrocaObrigatoria) return;
    final enviado = _bearer(response.requestOptions);
    if (enviado == null || enviado == _senhaTrocaAvisadaPara) return;
    // Marca antes de esperar: requisições concorrentes não avisam de novo.
    _senhaTrocaAvisadaPara = enviado;
    final SessaoApp? guardada;
    try {
      guardada = await _sessions.load();
    } catch (_) {
      return;
    }
    if (guardada?.accessToken != enviado) return;
    _onSenhaTrocaObrigatoria?.call();
  }

  /// Token a usar na repetição, depois de garantir que o par novo foi salvo.
  /// Lança `cancelado` se a sessão guardada não é a de [enviado].
  Future<String> _tokenParaRepetir(String enviado) async {
    var voo = _refreshEmAndamento;
    if (voo == null) {
      final atual = await _sessions.load();
      if (atual == null) throw _sessaoInvalida();
      if (atual.accessToken != enviado) {
        // Outra requisição já renovou enquanto esta esperava a resposta:
        // repete com o sucessor. Sessão alheia (novo login): cancela.
        if (_mesmaSessao(enviado, atual.accessToken)) return atual.accessToken;
        throw _cancelado();
      }
      voo = _refreshEmAndamento ??= _renovar(enviado).whenComplete(() {
        _refreshEmAndamento = null;
      });
    }
    final nova = await voo;
    // O refresh em voo pode ser de outra sessão: nunca usar o token dela.
    if (!_mesmaSessao(enviado, nova.accessToken)) throw _cancelado();
    return nova.accessToken;
  }

  /// Um único refresh. [enviado] é o access token que levou o 401.
  Future<SessaoApp> _renovar(String enviado) async {
    try {
      final sessao = await _sessions.load();
      if (sessao == null) throw _sessaoInvalida();
      // Repete a conferência de [_tokenParaRepetir]: a sessão guardada pode
      // ter mudado entre as duas leituras.
      if (sessao.accessToken != enviado) {
        if (_mesmaSessao(enviado, sessao.accessToken)) return sessao;
        throw _cancelado();
      }
      final instalacaoId = await _sessions.instalacaoId();

      AppException? ultima;
      for (var tentativa = 0; tentativa < 2; tentativa++) {
        if (tentativa > 0) await _delay(_refreshRetryDelay);
        try {
          final nova = await _refresh(sessao.refreshToken, instalacaoId);
          // A sessão terminou (logout, novo login) durante o refresh: não
          // ressuscita a antiga nem sobrescreve a nova.
          final agora = await _sessions.load();
          if (agora?.accessToken != enviado) throw _cancelado();
          _registrarSucessor(enviado, nova.accessToken);
          // Salva o par novo ANTES de qualquer repetição.
          await _sessions.save(nova);
          return nova;
        } on AppException catch (e) {
          // O servidor só responde 401 SESSAO_INVALIDA no refresh; qualquer
          // 401 ali é tratado igual.
          if (e.code == AppErrorCode.sessaoInvalida ||
              e.code == AppErrorCode.credenciaisInvalidas ||
              e.statusCode == 401) {
            throw await _expirar(enviado, _sessaoInvalida());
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

  /// Encerra a sessão de [enviado] e devolve o erro com que rejeitar:
  /// - sessão guardada é a mesma: apaga, avisa [_onSessionExpired] e devolve
  ///   [erro];
  /// - já não há sessão (outra requisição expirou antes): devolve [erro] sem
  ///   avisar de novo;
  /// - sessão guardada é outra (novo login): não toca em nada e devolve
  ///   `cancelado`.
  ///
  /// Serializado: várias requisições falhando juntas avisam uma única vez.
  Future<AppException> _expirar(String? enviado, AppException erro) {
    final resultado = _filaExpiracao.then((_) async {
      final sessao = await _sessions.load();
      if (sessao == null) return erro;
      if (enviado == null || !_mesmaSessao(enviado, sessao.accessToken)) {
        return _cancelado();
      }
      await _sessions.clear();
      _sucessores.clear();
      _onSessionExpired();
      return erro;
    });
    _filaExpiracao = resultado.then<void>((_) {}, onError: (_) {});
    return resultado;
  }

  /// [guardado] é [enviado] ou um sucessor dele emitido por este
  /// interceptor.
  bool _mesmaSessao(String enviado, String guardado) {
    String? token = enviado;
    for (var i = 0; token != null && i <= _maxSucessores; i++) {
      if (token == guardado) return true;
      token = _sucessores[token];
    }
    return false;
  }

  void _registrarSucessor(String anterior, String novo) {
    _sucessores[anterior] = novo;
    while (_sucessores.length > _maxSucessores) {
      _sucessores.remove(_sucessores.keys.first);
    }
  }

  AppException _sessaoInvalida() => mapError(
    statusCode: 401,
    body: const <String, Object?>{'code': 'SESSAO_INVALIDA'},
  );

  /// Rejeição silenciosa: a requisição é de uma sessão que já não é a atual.
  AppException _cancelado() => const AppException(
    code: AppErrorCode.cancelado,
    message: 'Operação cancelada.',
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
