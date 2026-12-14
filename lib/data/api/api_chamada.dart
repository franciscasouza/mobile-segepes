import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import 'dio_factory.dart';

/// Converte [json] com [ler]. É o ÚNICO ponto que traduz um corpo 2xx fora do
/// formato esperado (`FormatException` e `TypeError` de qualquer `fromJson`)
/// em [respostaInvalida]: uma resposta malformada mostra o estado de erro em
/// vez de derrubar a tela.
T lerJson<T>(Object? json, T Function(Object? json) ler, {int? statusCode}) {
  try {
    return ler(json);
  } on FormatException {
    throw respostaInvalida(statusCode: statusCode);
  } on TypeError {
    throw respostaInvalida(statusCode: statusCode);
  }
}

/// Lê um objeto JSON com [ler].
T lerObjeto<T>(
  Object? json,
  T Function(Map<String, dynamic> json) ler, {
  int? statusCode,
}) => lerJson(
  json,
  (j) => ler(j as Map<String, dynamic>),
  statusCode: statusCode,
);

/// Lê uma lista de objetos JSON com [ler].
List<T> lerLista<T>(
  Object? json,
  T Function(Map<String, dynamic> json) ler, {
  int? statusCode,
}) => lerJson(
  json,
  (j) => List<T>.unmodifiable(
    (j as List<dynamic>).map((e) => ler(e as Map<String, dynamic>)),
  ),
  statusCode: statusCode,
);

/// Chamadas sobre o Dio autenticado (`buildAuthedDio`). Lança sempre
/// [AppException]: respostas fora de 2xx chegam como `Response` e são
/// mapeadas aqui; só falha de transporte e o resultado final de autenticação
/// chegam como `DioException` (lidos por [appExceptionOf]).
///
/// Não escreve em log e não coloca dado do servidor em mensagens.
class ApiChamada {
  ApiChamada(this._dio);

  final Dio _dio;

  /// Devolve o `data` do envelope de sucesso (ou `null` se o corpo não for um
  /// envelope; quem converte decide, via [lerJson]).
  Future<Object?> dados(
    String metodo,
    String caminho, {
    Map<String, Object?>? query,
    Object? corpo,
    Duration? tempoDeResposta,
  }) async {
    final r = await _enviar(
      metodo,
      caminho,
      query: query,
      corpo: corpo,
      tempoDeResposta: tempoDeResposta,
    );
    return unwrapData(decodeBody(r));
  }

  /// Resposta de sucesso sem corpo útil (`204`).
  Future<void> vazio(
    String metodo,
    String caminho, {
    Map<String, Object?>? query,
    Object? corpo,
  }) async {
    await _enviar(metodo, caminho, query: query, corpo: corpo);
  }

  /// Corpo binário (foto, PDF). Um `2xx` com corpo vazio é resposta inválida.
  Future<Uint8List> bytes(String caminho) async {
    final r = await _enviar('GET', caminho, bytes: true);
    final dados = r.data;
    if (dados is! List<int> || dados.isEmpty) {
      throw respostaInvalida(statusCode: r.statusCode);
    }
    return dados is Uint8List ? dados : Uint8List.fromList(dados);
  }

  /// Faz a chamada e garante 2xx; qualquer outra coisa vira [AppException].
  Future<Response<dynamic>> _enviar(
    String metodo,
    String caminho, {
    Map<String, Object?>? query,
    Object? corpo,
    bool bytes = false,
    Duration? tempoDeResposta,
  }) async {
    final Response<dynamic> resposta;
    try {
      resposta = await _dio.request<dynamic>(
        caminho,
        data: corpo,
        queryParameters: query,
        options: Options(
          method: metodo,
          responseType: bytes ? ResponseType.bytes : null,
          receiveTimeout: tempoDeResposta,
        ),
      );
    } on DioException catch (e) {
      throw appExceptionOf(e);
    }
    final status = resposta.statusCode;
    if (status == null || status < 200 || status > 299) {
      // Também decodifica o corpo de erro quando o pedido era binário.
      throw mapError(statusCode: status, body: decodeBody(resposta));
    }
    return resposta;
  }
}
