import 'dart:convert';

import '../../core/errors/app_exception.dart';
import 'cache_store.dart';

/// Dado carregado: [antigo] é `true` quando veio do cache e [fetchedAt] é o
/// instante em que foi gravado (nunca o de agora).
class Loaded<T> {
  const Loaded({
    required this.data,
    required this.fetchedAt,
    required this.antigo,
  });

  final T data;
  final DateTime fetchedAt;
  final bool antigo;
}

/// Busca no servidor e grava o resultado; serve o cache só se a busca falhar
/// por falta de conexão, `5xx` ou manutenção ([AppException.podeUsarCache]).
/// Qualquer outro erro (incluindo `4xx` e `404`) é relançado.
///
/// [fetch] devolve o `data` JSON já desembrulhado. Entrada de cache que não
/// passa em [parse] (JSON corrompido ou formato antigo) conta como ausente.
Future<Loaded<T>> cachedFetch<T>({
  required CacheStore cache,
  required String key,
  required Future<Object?> Function() fetch,
  required T Function(Object? json) parse,
  DateTime Function() agora = DateTime.now,
}) async {
  // Se o cache for apagado enquanto a resposta vem (logout/troca de contexto),
  // o dado ainda é devolvido a quem pediu, mas não é gravado: não ressuscita
  // dados da sessão anterior.
  final geracao = cache.geracao;
  final Object? data;
  try {
    data = await fetch();
  } on AppException catch (e) {
    if (!e.podeUsarCache) rethrow;
    final antigo = await _lerDoCache(cache, key, parse);
    if (antigo == null) rethrow;
    return antigo;
  }

  final valor = parse(data);
  final instante = agora();
  if (cache.geracao == geracao) {
    try {
      await cache.write(key, jsonEncode(data), fetchedAt: instante);
    } on Object {
      // Falha ao gravar o cache não pode derrubar um dado que acabou de chegar.
    }
  }
  return Loaded<T>(data: valor, fetchedAt: instante, antigo: false);
}

Future<Loaded<T>?> _lerDoCache<T>(
  CacheStore cache,
  String key,
  T Function(Object? json) parse,
) async {
  final CacheEntry? entrada;
  try {
    entrada = await cache.read(key);
  } on Object {
    return null;
  }
  if (entrada == null) return null;
  try {
    return Loaded<T>(
      data: parse(jsonDecode(entrada.json)),
      fetchedAt: entrada.fetchedAt,
      antigo: true,
    );
  } on Object {
    // Entrada corrompida ou de formato antigo: conta como ausente, e o erro
    // original da rede é o que sobe.
    return null;
  }
}
