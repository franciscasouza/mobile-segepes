import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/cache/lazy_cache_store.dart';

/// Simula o `DriftCacheStore` de um banco que só falha na PRIMEIRA consulta
/// (`NativeDatabase.createInBackground` abre de forma preguiçosa e o SQLCipher
/// é exigido só ali).
class _CacheQueFalhaNaPrimeiraConsulta implements CacheStore {
  @override
  int get geracao => 0;

  @override
  Future<CacheEntry?> read(String key) =>
      Future<CacheEntry?>.error(StateError('SQLCipher indisponível'));

  @override
  Future<void> write(String key, String json, {DateTime? fetchedAt}) =>
      Future<void>.error(StateError('SQLCipher indisponível'));

  @override
  Future<void> clear() =>
      Future<void>.error(StateError('SQLCipher indisponível'));
}

void main() {
  var apagamentos = 0;
  setUp(() => apagamentos = 0);

  LazyCacheStore criar(
    Future<CacheStore> Function() abrir, {
    Future<void> Function()? apagar,
  }) => LazyCacheStore(
    abrir,
    apagarArquivos: apagar ?? () async => apagamentos++,
  );

  test('abre o banco uma única vez, mesmo com chamadas concorrentes', () async {
    var aberturas = 0;
    final lazy = criar(() async {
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
    expect(apagamentos, 0); // banco saudável: nunca apaga arquivo
  });

  test('delegates read/write/clear ao cache aberto', () async {
    final interno = InMemoryCacheStore();
    final lazy = criar(() async => interno);

    await lazy.write('k', '{"a":1}');
    expect((await lazy.read('k'))!.json, '{"a":1}');
    await lazy.clear();
    expect(await lazy.read('k'), isNull);
    expect(interno.geracao, 1);
  });

  test('não abre nada até o primeiro uso', () async {
    var aberturas = 0;
    criar(() async {
      aberturas++;
      return InMemoryCacheStore();
    });
    await Future<void>.delayed(Duration.zero);
    expect(aberturas, 0);
  });

  test('clear incrementa a geração de forma síncrona', () async {
    final lazy = criar(() async => InMemoryCacheStore());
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
      final lazy = criar(() => abrir.future);

      final gravando = lazy.write('k', 'antigo'); // pedido antes do clear
      final limpando = lazy.clear();
      abrir.complete(interno);
      await Future.wait([gravando, limpando]);

      expect(await interno.read('k'), isNull);
    },
  );

  test('gravação pedida depois do clear é mantida', () async {
    final interno = InMemoryCacheStore();
    final lazy = criar(() async => interno);
    await lazy.clear();
    await lazy.write('k', 'novo');
    expect((await lazy.read('k'))!.json, 'novo');
  });

  group('banco que não abre', () {
    test('(a) sem cache: read nulo, write sem efeito, clear apaga o arquivo '
        'e termina sem erro', () async {
      var aberturas = 0;
      final lazy = criar(() async {
        aberturas++;
        throw StateError('keystore indisponível');
      });

      expect(await lazy.read('k'), isNull);
      await lazy.write('k', 'x');
      expect(await lazy.read('k'), isNull);
      expect(aberturas, 1); // sem nova tentativa enquanto não houver clear
      expect(apagamentos, 0);

      await lazy.clear(); // login/logout não pode falhar nem deixar dado

      expect(apagamentos, 1);
    });

    test('(b) se não conseguir apagar o arquivo, clear lança (falha fechado) '
        'e as leituras continuam sem cache', () async {
      var aberturas = 0;
      var tentativas = 0;
      final lazy = criar(
        () async {
          aberturas++;
          throw StateError('x');
        },
        apagar: () async {
          tentativas++;
          throw StateError('arquivo em uso');
        },
      );

      await expectLater(lazy.clear(), throwsStateError);
      expect(tentativas, 1);

      // Não reabriu: o estado de falha só é descartado depois de apagar.
      expect(await lazy.read('k'), isNull);
      expect(aberturas, 1);

      // Nova tentativa de clear tenta apagar de novo.
      await expectLater(lazy.clear(), throwsStateError);
      expect(tentativas, 2);
    });

    test('(c) depois do clear que apagou, uma nova abertura que dá certo '
        'funciona', () async {
      var aberturas = 0;
      final interno = InMemoryCacheStore();
      final lazy = criar(() async {
        aberturas++;
        if (aberturas == 1) throw StateError('keystore momentaneamente fora');
        return interno;
      });

      expect(await lazy.read('k'), isNull);
      await lazy.clear();
      expect(apagamentos, 1);

      await lazy.write('k', 'novo');
      expect((await lazy.read('k'))!.json, 'novo');
      expect(aberturas, 2);

      // Banco saudável: clear volta a delegar e não apaga arquivo.
      await lazy.clear();
      expect(apagamentos, 1);
      expect(await lazy.read('k'), isNull);
    });

    test('(d) banco que só falha na primeira consulta é tratado como falha '
        'de abertura, e não derruba o clear', () async {
      var aberturas = 0;
      final lazy = criar(() async {
        aberturas++;
        return _CacheQueFalhaNaPrimeiraConsulta();
      });

      // O clear do login: não pode lançar o erro do SQLCipher.
      await lazy.clear();

      expect(apagamentos, 1);
      expect(await lazy.read('k'), isNull);
      await lazy.write('k', 'x'); // sem efeito, sem erro
      expect(aberturas, 2); // o clear que apagou liberou uma nova tentativa
      expect(apagamentos, 1); // ler/gravar nunca apaga
    });

    test(
      'clears simultâneos com banco indisponível apagam em sequência',
      () async {
        var emAndamento = 0;
        var maximo = 0;
        final lazy = criar(
          () async => throw StateError('x'),
          apagar: () async {
            emAndamento++;
            if (emAndamento > maximo) maximo = emAndamento;
            await Future<void>.delayed(const Duration(milliseconds: 5));
            emAndamento--;
            apagamentos++;
          },
        );

        await Future.wait([lazy.clear(), lazy.clear(), lazy.clear()]);

        expect(maximo, 1);
        expect(apagamentos, greaterThanOrEqualTo(1));
      },
    );
  });
}
