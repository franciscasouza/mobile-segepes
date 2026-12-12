import 'dart:async';

import 'cache_store.dart';

/// [CacheStore] que abre o banco criptografado só no primeiro uso, UMA vez
/// (um único `Future` compartilhado), e nunca derruba o login.
///
/// Se [abrir] falhar (chave indisponível, SQLCipher ausente, arquivo ilegível),
/// as leituras seguem sem cache (`read` nulo, `write` e `clear` sem efeito);
/// nunca há fallback para um banco sem criptografia. A falha vale até o fim do
/// processo (não há nova tentativa).
class LazyCacheStore implements CacheStore {
  LazyCacheStore(Future<CacheStore> Function() abrir) : _abrir = abrir;

  final Future<CacheStore> Function() _abrir;
  Future<CacheStore?>? _aberto;

  @override
  int get geracao => _geracao;
  int _geracao = 0;

  Future<CacheStore?> _delegado() => _aberto ??= _tentarAbrir();

  Future<CacheStore?> _tentarAbrir() async {
    try {
      return await _abrir();
    } on Object {
      return null; // sem cache: só rede
    }
  }

  @override
  Future<CacheEntry?> read(String key) async => (await _delegado())?.read(key);

  @override
  Future<void> write(String key, String json, {DateTime? fetchedAt}) async {
    await (await _delegado())?.write(key, json, fetchedAt: fetchedAt);
  }

  @override
  Future<void> clear() async {
    _geracao++;
    await (await _delegado())?.clear();
  }
}
