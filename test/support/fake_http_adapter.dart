import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Resposta programada do adapter falso.
class FakeResponse {
  const FakeResponse._(
    this.status,
    this.body,
    this.headers,
    this.transport,
    this.delay,
  );

  FakeResponse.json(int status, Object? json, {Duration delay = Duration.zero})
    : this._(
        status,
        jsonEncode(json),
        const <String, List<String>>{
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        },
        false,
        delay,
      );

  FakeResponse.text(
    int status,
    String text, {
    String contentType = 'text/plain; charset=utf-8',
    Duration delay = Duration.zero,
  }) : this._(
         status,
         text,
         <String, List<String>>{
           Headers.contentTypeHeader: [contentType],
         },
         false,
         delay,
       );

  /// Falha de conexão (sem resposta).
  const FakeResponse.transportFailure({Duration delay = Duration.zero})
    : this._(0, '', const <String, List<String>>{}, true, delay);

  /// Atraso extra só desta resposta (além do atraso global do adapter).
  final Duration delay;
  final int status;
  final String body;
  final Map<String, List<String>> headers;
  final bool transport;
}

/// Adapter sem rede: roteia por `"MÉTODO caminho"` (caminho relativo à base,
/// ex.: `GET aluno/boletim`), consome uma fila de respostas por rota e conta
/// as chamadas. [delay] faz as respostas chegarem depois de todas as
/// requisições concorrentes terem sido enviadas.
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(
    Map<String, List<FakeResponse>> routes, {
    this.delay = Duration.zero,
    this.onFetch,
  }) : _queues = {for (final e in routes.entries) e.key: Queue.of(e.value)};

  final Duration delay;

  /// Chamado (e aguardado) a cada requisição, antes de responder.
  final Future<void> Function(RequestOptions)? onFetch;
  final Map<String, Queue<FakeResponse>> _queues;
  final List<RequestOptions> requests = <RequestOptions>[];

  String? _routeOf(RequestOptions o) {
    final path = o.uri.path;
    for (final key in _queues.keys) {
      final i = key.indexOf(' ');
      if (key.substring(0, i) == o.method &&
          path.endsWith('/${key.substring(i + 1)}')) {
        return key;
      }
    }
    return null;
  }

  /// Quantas requisições chegaram à rota (inclui as sem resposta).
  int calls(String route) => requests.where((o) => _routeOf(o) == route).length;

  /// As requisições da rota, na ordem de chegada.
  List<RequestOptions> requestsFor(String route) =>
      requests.where((o) => _routeOf(o) == route).toList();

  /// Header `Authorization` de cada chamada da rota.
  List<String?> authorizationsFor(String route) =>
      requestsFor(route)
          .map((o) => o.headers['Authorization'] as String?)
          .toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await onFetch?.call(options);
    final route = _routeOf(options);
    final queue = route == null ? null : _queues[route];
    if (queue == null || queue.isEmpty) {
      throw StateError('Sem resposta programada para a rota ${options.path}');
    }
    final response = queue.removeFirst();
    final total = delay + response.delay;
    if (total > Duration.zero) await Future<void>.delayed(total);
    if (response.transport) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'falha de conexao simulada',
      );
    }
    return ResponseBody.fromString(
      response.body,
      response.status,
      headers: response.headers,
    );
  }

  @override
  void close({bool force = false}) {}
}
