// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'cache_store.dart';

/// [CacheStore] que abre o banco criptografado só no primeiro uso, uma vez
/// por vez (um único `Future` compartilhado), e nunca derruba o login.
///
/// Política quando o banco NÃO abre (chave indisponível, SQLCipher ausente,
/// arquivo ocupado ou ilegível):
/// - as leituras seguem sem cache (`read` nulo, `write` sem efeito); nunca há
///   fallback para um banco sem criptografia;
/// - [clear] APAGA os arquivos do banco por caminho ([apagarArquivos], sem
///   precisar de chave), para que o cache de um usuário não sobreviva ao
///   próximo; se não conseguir apagar, LANÇA (quem chama falha fechado);
/// - só um [clear] que apagou com sucesso descarta o estado de falha: a
///   próxima operação tenta abrir de novo (uma falha transitória não deixa o
///   app sem cache até reiniciar).
///
/// A abertura é forçada com uma consulta de sondagem: o Drift abre o arquivo
/// de forma preguiçosa e o SQLCipher só é exigido na primeira consulta, e uma
/// falha ali tem de ser tratada como falha de abertura.
class LazyCacheStore implements CacheStore {
  LazyCacheStore(
    Future<CacheStore> Function() abrir, {
    required Future<void> Function() apagarArquivos,
  }) : _abrir = abrir,
       _apagarArquivos = apagarArquivos;

  final Future<CacheStore> Function() _abrir;
  final Future<void> Function() _apagarArquivos;
  Future<CacheStore?>? _aberto;

  /// Fila dos [clear]: um por vez, para que o apagamento de arquivos não
  /// concorra com uma reabertura.
  Future<void> _fila = Future<void>.value();

  @override
  int get geracao => _geracao;
  int _geracao = 0;

  Future<CacheStore?> _delegado() => _aberto ??= _tentarAbrir();

  Future<CacheStore?> _tentarAbrir() async {
    try {
      final cache = await _abrir();
      // Força a abertura real (e a exigência do SQLCipher) já aqui.
      await cache.read('__abertura__');
      return cache;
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
  Future<void> clear() {
    _geracao++;
    final f = _fila.catchError((Object _) {}).then((_) => _limpar());
    _fila = f;
    return f;
  }

  Future<void> _limpar() async {
    final aberto = _aberto;
    final cache = await _delegado();
    if (cache != null) {
      await cache.clear();
      return;
    }
    // Sem banco utilizável: apaga os arquivos (lança se falhar) e só então
    // esquece a falha, para a próxima operação tentar abrir de novo.
    await _apagarArquivos();
    if (identical(_aberto, aberto) || aberto == null) _aberto = null;
  }
}
