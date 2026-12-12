import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/cache/app_database.dart';
import 'package:segepes_app/data/cache/cache_store.dart';

void main() {
  late AppDatabase db;
  late DriftCacheStore store;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = DriftCacheStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('read de chave inexistente devolve null', () async {
    expect(await store.read('nada'), isNull);
  });

  test('write seguido de read preserva json e fetchedAt', () async {
    final antes = DateTime.now();
    await store.write('k', '{"a":1}');
    final depois = DateTime.now();

    final e = await store.read('k');
    expect(e, isNotNull);
    expect(e!.json, '{"a":1}');
    expect(e.fetchedAt.isBefore(antes), isFalse);
    expect(e.fetchedAt.isAfter(depois), isFalse);
  });

  test('fetchedAt preserva milissegundos e o instante informado', () async {
    final instante = DateTime.utc(2026, 3, 1, 10, 0, 0, 123);
    final fixo = DriftCacheStore(db, agora: () => instante);
    await fixo.write('k', '[]');

    final e = await fixo.read('k');
    expect(e!.fetchedAt.isAtSameMomentAs(instante), isTrue);
  });

  test('write na mesma chave sobrescreve json e fetchedAt', () async {
    var relogio = DateTime.utc(2026, 1, 1);
    final s = DriftCacheStore(db, agora: () => relogio);
    await s.write('k', '"primeiro"');
    relogio = DateTime.utc(2026, 1, 2);
    await s.write('k', '"segundo"');

    final e = await s.read('k');
    expect(e!.json, '"segundo"');
    expect(e.fetchedAt.isAtSameMomentAs(DateTime.utc(2026, 1, 2)), isTrue);
    expect(await db.select(db.cacheEntries).get(), hasLength(1));
  });

  test('write com fetchedAt explícito grava esse instante', () async {
    final instante = DateTime.utc(2026, 2, 3, 4, 5, 6, 789);
    await store.write('k', '1', fetchedAt: instante);
    expect(
      (await store.read('k'))!.fetchedAt.isAtSameMomentAs(instante),
      isTrue,
    );
  });

  test('chaves diferentes não se misturam', () async {
    await store.write('a', '1');
    await store.write('b', '2');
    expect((await store.read('a'))!.json, '1');
    expect((await store.read('b'))!.json, '2');
  });

  test('clear esvazia a tabela', () async {
    await store.write('a', '1');
    await store.write('b', '2');
    await store.clear();
    expect(await store.read('a'), isNull);
    expect(await store.read('b'), isNull);
    expect(await db.select(db.cacheEntries).get(), isEmpty);
  });

  group('geracao', () {
    test(
      'cada pedido de clear incrementa a geração (inclusive os que juntam)',
      () async {
        final g0 = store.geracao;
        final a = store.clear();
        expect(store.geracao, g0 + 1);
        final b = store.clear();
        expect(store.geracao, g0 + 2);
        await Future.wait([a, b]);
        expect(store.geracao, g0 + 2);
      },
    );

    test('write e read não alteram a geração', () async {
      final g0 = store.geracao;
      await store.write('a', '1');
      await store.read('a');
      expect(store.geracao, g0);
    });

    test('InMemoryCacheStore: clear incrementa a geração', () async {
      final m = InMemoryCacheStore();
      final g0 = m.geracao;
      await m.clear();
      expect(m.geracao, g0 + 1);
    });
  });

  group('clear concorrente', () {
    // Discriminante contra um clear ingênuo (que junta toda chamada ao clear
    // em andamento): "um clear chamado depois de uma escrita remove essa
    // escrita". Os testes de 2 e 10 clears simultâneos passam mesmo com a
    // versão ingênua; servem só para garantir que nada lança.
    test('duas chamadas simultâneas não lançam e esvaziam o cache', () async {
      await store.write('a', '1');
      await store.write('b', '2');

      await Future.wait([store.clear(), store.clear()]);

      expect(await db.select(db.cacheEntries).get(), isEmpty);
    });

    test('muitas chamadas simultâneas não lançam', () async {
      await store.write('a', '1');
      await Future.wait([for (var i = 0; i < 10; i++) store.clear()]);
      expect(await store.read('a'), isNull);
    });

    test('write depois de clear grava normalmente', () async {
      await store.write('a', '1');
      await store.clear();
      await store.write('b', '2');
      expect(await store.read('a'), isNull);
      expect((await store.read('b'))!.json, '2');
    });

    test('clear durante escritas não lança e um clear final esvazia', () async {
      final futuros = <Future<void>>[
        store.write('a', '1'),
        store.clear(),
        store.write('b', '2'),
        store.clear(),
        store.write('c', '3'),
        store.clear(),
      ];
      await Future.wait(futuros);

      await store.clear();
      expect(await db.select(db.cacheEntries).get(), isEmpty);
    });

    test(
      'um clear chamado depois de uma escrita remove essa escrita',
      () async {
        // Um clear já em andamento não pode "absorver" um clear posterior: a
        // escrita feita entre os dois precisa sumir.
        final primeiro = store.clear();
        final escrita = store.write('x', '1');
        final segundo = store.clear();
        await Future.wait([primeiro, escrita, segundo]);

        expect(await store.read('x'), isNull);
      },
    );

    test(
      'depois de um clear concluído, um novo clear volta a executar',
      () async {
        await store.clear();
        await store.write('a', '1');
        await store.clear();
        expect(await store.read('a'), isNull);
      },
    );
  });

  group('InMemoryCacheStore', () {
    test('write/read/clear', () async {
      final m = InMemoryCacheStore(agora: () => DateTime.utc(2026, 1, 1));
      await m.write('k', 'v');
      expect((await m.read('k'))!.json, 'v');
      await m.clear();
      expect(await m.read('k'), isNull);
    });
  });
}
