import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/cache/lazy_cache_store.dart';

void main() {
  test('abre o banco uma única vez, mesmo com chamadas concorrentes', () async {
    var aberturas = 0;
    final lazy = LazyCacheStore(() async {
      aberturas++;
      return InMemoryCacheStore();
    });

    await Future.wait([
      lazy.write('a', '1'),
      lazy.read('a'),
      lazy.clear(),
      lazy.read('b'),
    ]);
    await lazy.write('c', '2');

    expect(aberturas, 1);
  });

  test('delegates read/write/clear ao cache aberto', () async {
    final interno = InMemoryCacheStore();
    final lazy = LazyCacheStore(() async => interno);

    await lazy.write('k', '{"a":1}');
    expect((await lazy.read('k'))!.json, '{"a":1}');
    await lazy.clear();
    expect(await lazy.read('k'), isNull);
    expect(interno.geracao, 1);
  });

  test('não abre nada até o primeiro uso', () async {
    var aberturas = 0;
    LazyCacheStore(() async {
      aberturas++;
      return InMemoryCacheStore();
    });
    await Future<void>.delayed(Duration.zero);
    expect(aberturas, 0);
  });

  test('falha ao abrir: sem cache (read nulo, write e clear sem erro), '
      'abre uma vez só e nunca cai para outro banco', () async {
    var aberturas = 0;
    final lazy = LazyCacheStore(() async {
      aberturas++;
      throw StateError('sqlcipher indisponível');
    });

    expect(await lazy.read('k'), isNull);
    await lazy.write('k', 'x');
    expect(await lazy.read('k'), isNull);
    await lazy.clear();
    await lazy.clear();

    expect(aberturas, 1);
  });

  test('clear incrementa a geração de forma síncrona', () async {
    final lazy = LazyCacheStore(() async => InMemoryCacheStore());
    final g = lazy.geracao;
    final f = lazy.clear();
    expect(lazy.geracao, g + 1);
    await f;
    await lazy.clear();
    expect(lazy.geracao, g + 2);
  });

  test(
    'clear durante a abertura descarta a gravação que estava pendente',
    () async {
      final abrir = Completer<CacheStore>();
      final interno = InMemoryCacheStore();
      final lazy = LazyCacheStore(() => abrir.future);

      final gravando = lazy.write('k', 'antigo'); // pedido antes do clear
      final limpando = lazy.clear();
      abrir.complete(interno);
      await Future.wait([gravando, limpando]);

      expect(await interno.read('k'), isNull);
    },
  );

  test('gravação pedida depois do clear é mantida', () async {
    final interno = InMemoryCacheStore();
    final lazy = LazyCacheStore(() async => interno);
    await lazy.clear();
    await lazy.write('k', 'novo');
    expect((await lazy.read('k'))!.json, 'novo');
  });
}
