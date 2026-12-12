import 'dart:async';

import 'app_database.dart';

class CacheEntry {
  const CacheEntry({required this.json, required this.fetchedAt});

  final String json;
  final DateTime fetchedAt;
}

/// Cache de leitura (somente dados do aluno). [fetchedAt] é o instante da
/// gravação; quando omitido, o relógio da implementação.
abstract class CacheStore {
  Future<CacheEntry?> read(String key);
  Future<void> write(String key, String json, {DateTime? fetchedAt});
  Future<void> clear();

  /// Contador incrementado por TODO pedido de [clear]. Quem grava depois de
  /// uma espera (rede) captura o valor antes e não grava se ele mudou: o
  /// cache foi apagado (logout, troca de contexto) enquanto a resposta vinha.
  int get geracao;
}

class DriftCacheStore implements CacheStore {
  DriftCacheStore(this._db, {this.agora = DateTime.now});

  final AppDatabase _db;

  /// Relógio injetável (testes).
  final DateTime Function() agora;

  @override
  int get geracao => _geracao;
  int _geracao = 0;

  // `clear()` pode ser chamado duas vezes ao mesmo tempo (logout). Executa um
  // por vez; chamadas que chegam durante um clear em andamento esperam UM
  // clear seguinte (compartilhado), que também apaga o que foi escrito depois
  // de o primeiro começar.
  Future<void>? _emAndamento;
  Future<void>? _seguinte;

  @override
  Future<CacheEntry?> read(String key) async {
    final row = await (_db.select(
      _db.cacheEntries,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    if (row == null) return null;
    return CacheEntry(json: row.json, fetchedAt: row.fetchedAt);
  }

  @override
  Future<void> write(String key, String json, {DateTime? fetchedAt}) async {
    await _db
        .into(_db.cacheEntries)
        .insertOnConflictUpdate(
          CacheEntriesCompanion.insert(
            key: key,
            json: json,
            fetchedAt: fetchedAt ?? agora(),
          ),
        );
  }

  @override
  Future<void> clear() {
    _geracao++;
    final seguinte = _seguinte;
    if (seguinte != null) return seguinte;

    final atual = _emAndamento;
    if (atual == null) return _iniciarClear();

    return _seguinte = atual.then<void>((_) {}, onError: (Object _) {}).then((
      _,
    ) {
      _seguinte = null;
      return _iniciarClear();
    });
  }

  Future<void> _iniciarClear() {
    final f = _db
        .delete(_db.cacheEntries)
        .go()
        .then<void>((_) {})
        .whenComplete(() => _emAndamento = null);
    return _emAndamento = f;
  }
}

/// Implementação em memória, para testes.
class InMemoryCacheStore implements CacheStore {
  InMemoryCacheStore({this.agora = DateTime.now});

  /// Relógio injetável (testes).
  final DateTime Function() agora;
  final Map<String, CacheEntry> _entradas = {};

  @override
  Future<CacheEntry?> read(String key) async => _entradas[key];

  @override
  Future<void> write(String key, String json, {DateTime? fetchedAt}) async {
    _entradas[key] = CacheEntry(json: json, fetchedAt: fetchedAt ?? agora());
  }

  @override
  int get geracao => _geracao;
  int _geracao = 0;

  @override
  Future<void> clear() async {
    _geracao++;
    _entradas.clear();
  }
}
