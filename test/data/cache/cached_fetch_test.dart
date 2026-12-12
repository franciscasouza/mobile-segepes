import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/cache/app_database.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/cache/cached_fetch.dart';

AppException _erro(AppErrorCode code, {int? status}) =>
    AppException(code: code, message: 'mensagem', statusCode: status);

Object? _identidade(Object? json) => json;

Map<String, Object?> _parseMapa(Object? json) =>
    (json! as Map<String, Object?>);

class _CacheQueNaoGrava extends InMemoryCacheStore {
  @override
  Future<void> write(String key, String json, {DateTime? fetchedAt}) =>
      Future<void>.error(StateError('disco cheio'));
}

void main() {
  final escritaOriginal = DateTime.utc(2026, 3, 1, 10, 0, 0);
  final agoraFixo = DateTime.utc(2026, 3, 5, 12, 30, 0);
  late InMemoryCacheStore cache;

  setUp(() {
    cache = InMemoryCacheStore(agora: () => escritaOriginal);
  });

  Future<void> semearCache() =>
      cache.write('chave', jsonEncode(<String, Object?>{'valor': 'antigo'}));

  group('sucesso', () {
    test('grava no cache e devolve antigo == false', () async {
      final r = await cachedFetch<Map<String, Object?>>(
        cache: cache,
        key: 'chave',
        fetch: () async => <String, Object?>{'valor': 'novo'},
        parse: _parseMapa,
        agora: () => agoraFixo,
      );

      expect(r.data, {'valor': 'novo'});
      expect(r.antigo, isFalse);
      expect(r.fetchedAt, agoraFixo);

      final gravado = await cache.read('chave');
      expect(gravado, isNotNull);
      expect(jsonDecode(gravado!.json), {'valor': 'novo'});
      expect(gravado.fetchedAt, agoraFixo);
    });

    test('falha ao gravar o cache não derruba o dado recém-buscado', () async {
      final r = await cachedFetch<Map<String, Object?>>(
        cache: _CacheQueNaoGrava(),
        key: 'chave',
        fetch: () async => <String, Object?>{'valor': 'novo'},
        parse: _parseMapa,
        agora: () => agoraFixo,
      );
      expect(r.data, {'valor': 'novo'});
      expect(r.antigo, isFalse);
    });

    test('sobrescreve a entrada anterior', () async {
      await semearCache();
      await cachedFetch<Object?>(
        cache: cache,
        key: 'chave',
        fetch: () async => <String, Object?>{'valor': 'novo'},
        parse: _identidade,
        agora: () => agoraFixo,
      );
      final gravado = await cache.read('chave');
      expect(jsonDecode(gravado!.json), {'valor': 'novo'});
    });
  });

  group('serve o cache somente quando podeUsarCache', () {
    for (final code in [
      AppErrorCode.offline,
      AppErrorCode.erroInterno,
      AppErrorCode.manutencao,
    ]) {
      test(
        '$code com entrada: devolve antigo com o fetchedAt original',
        () async {
          await semearCache();
          final r = await cachedFetch<Map<String, Object?>>(
            cache: cache,
            key: 'chave',
            fetch: () async => throw _erro(code),
            parse: _parseMapa,
            agora: () => agoraFixo,
          );

          expect(r.antigo, isTrue);
          expect(r.data, {'valor': 'antigo'});
          expect(r.fetchedAt, escritaOriginal);
          expect(r.fetchedAt, isNot(agoraFixo));
        },
      );
    }

    test(
      'servir o cache não regrava a entrada (fetchedAt segue o original)',
      () async {
        await semearCache();
        await cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.offline),
          parse: _identidade,
          agora: () => agoraFixo,
        );
        expect((await cache.read('chave'))!.fetchedAt, escritaOriginal);
      },
    );

    test('offline sem entrada relança a exceção', () async {
      await expectLater(
        cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.offline),
          parse: _identidade,
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.offline,
          ),
        ),
      );
    });
  });

  group('nunca serve o cache em erro que não permite', () {
    final proibidos = <AppErrorCode, int?>{
      AppErrorCode.naoEncontrado: 404,
      AppErrorCode.requisicaoInvalida: 400,
      AppErrorCode.semPermissao: 403,
      AppErrorCode.sessaoInvalida: 401,
      AppErrorCode.naoAutenticado: 401,
      AppErrorCode.senhaTrocaObrigatoria: 403,
      AppErrorCode.perfilNaoDisponivel: 403,
      AppErrorCode.credenciaisInvalidas: 401,
      AppErrorCode.muitasRequisicoes: 429,
      AppErrorCode.desconhecido: null,
    };

    for (final entrada in proibidos.entries) {
      test('${entrada.key} relança mesmo com entrada no cache', () async {
        await semearCache();
        await expectLater(
          cachedFetch<Object?>(
            cache: cache,
            key: 'chave',
            fetch: () async => throw _erro(entrada.key, status: entrada.value),
            parse: _identidade,
          ),
          throwsA(
            isA<AppException>().having((e) => e.code, 'code', entrada.key),
          ),
        );
      });
    }

    test('404 não apaga nem altera a entrada guardada', () async {
      await semearCache();
      await expectLater(
        cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.naoEncontrado),
          parse: _identidade,
        ),
        throwsA(isA<AppException>()),
      );
      expect((await cache.read('chave'))!.fetchedAt, escritaOriginal);
    });

    test('exceção que não é AppException é relançada', () async {
      await semearCache();
      await expectLater(
        cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw StateError('inesperado'),
          parse: _identidade,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('entrada corrompida', () {
    test(
      'JSON inválido é tratado como sem entrada (relança o erro original)',
      () async {
        await cache.write('chave', '{isto nao e json');
        await expectLater(
          cachedFetch<Object?>(
            cache: cache,
            key: 'chave',
            fetch: () async => throw _erro(AppErrorCode.offline),
            parse: _identidade,
          ),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              AppErrorCode.offline,
            ),
          ),
        );
      },
    );

    test('parse lançando FormatException é tratado como sem entrada', () async {
      await semearCache();
      await expectLater(
        cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.erroInterno),
          parse: (_) => throw const FormatException('formato'),
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.erroInterno,
          ),
        ),
      );
    });

    test(
      'parse lançando qualquer erro não substitui a AppException original',
      () async {
        await semearCache();
        await expectLater(
          cachedFetch<Object?>(
            cache: cache,
            key: 'chave',
            fetch: () async => throw _erro(AppErrorCode.offline),
            parse: (_) => throw RangeError('inesperado'),
          ),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              AppErrorCode.offline,
            ),
          ),
        );
      },
    );

    test('parse lançando TypeError é tratado como sem entrada', () async {
      await cache.write('chave', jsonEncode(<Object?>['nao', 'e', 'mapa']));
      await expectLater(
        cachedFetch<Map<String, Object?>>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.manutencao),
          parse: (json) => json! as Map<String, Object?>,
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.manutencao,
          ),
        ),
      );
    });

    test(
      'um fetch bem-sucedido depois substitui a entrada corrompida',
      () async {
        await cache.write('chave', '{isto nao e json');
        final r = await cachedFetch<Map<String, Object?>>(
          cache: cache,
          key: 'chave',
          fetch: () async => <String, Object?>{'valor': 'novo'},
          parse: _parseMapa,
          agora: () => agoraFixo,
        );
        expect(r.antigo, isFalse);
        expect(jsonDecode((await cache.read('chave'))!.json), {
          'valor': 'novo',
        });
      },
    );

    test(
      'parse com falha no caminho de sucesso propaga (não é do cache)',
      () async {
        await expectLater(
          cachedFetch<Object?>(
            cache: cache,
            key: 'chave',
            fetch: () async => <String, Object?>{'valor': 1},
            parse: (_) => throw const FormatException('formato do servidor'),
          ),
          throwsA(isA<FormatException>()),
        );
        expect(await cache.read('chave'), isNull);
      },
    );
  });

  group('clear durante o fetch (geração do cache)', () {
    test(
      'clear com fetch pendente: nada é gravado e o dado é devolvido',
      () async {
        final resposta = Completer<Object?>();
        final futuro = cachedFetch<Map<String, Object?>>(
          cache: cache,
          key: 'chave',
          fetch: () => resposta.future,
          parse: _parseMapa,
          agora: () => agoraFixo,
        );

        await cache.clear(); // logout / troca de contexto no meio da requisição
        resposta.complete(<String, Object?>{'valor': 'da sessao anterior'});

        final r = await futuro;
        expect(r.data, {'valor': 'da sessao anterior'});
        expect(r.antigo, isFalse);
        expect(await cache.read('chave'), isNull);
      },
    );

    test('clear ANTES de o fetch começar: grava normalmente', () async {
      await cache.clear();
      await cachedFetch<Object?>(
        cache: cache,
        key: 'chave',
        fetch: () async => <String, Object?>{'valor': 'novo'},
        parse: _identidade,
        agora: () => agoraFixo,
      );
      expect(await cache.read('chave'), isNotNull);
    });

    test(
      'clear depois de o fetch terminar não impede a gravação anterior',
      () async {
        await cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => <String, Object?>{'valor': 'novo'},
          parse: _identidade,
        );
        expect(await cache.read('chave'), isNotNull);
        await cache.clear();
        expect(await cache.read('chave'), isNull);
      },
    );

    test('vários clears durante o fetch também impedem a gravação', () async {
      final resposta = Completer<Object?>();
      final futuro = cachedFetch<Object?>(
        cache: cache,
        key: 'chave',
        fetch: () => resposta.future,
        parse: _identidade,
      );
      await cache.clear();
      await cache.clear();
      resposta.complete(<String, Object?>{'a': 1});
      await futuro;
      expect(await cache.read('chave'), isNull);
    });

    test(
      'fetch que falha com clear no meio não serve cache de antes',
      () async {
        await semearCache();
        final resposta = Completer<Object?>();
        final futuro = cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () => resposta.future,
          parse: _identidade,
        );
        await cache.clear();
        resposta.completeError(_erro(AppErrorCode.offline));
        await expectLater(futuro, throwsA(isA<AppException>()));
      },
    );

    test('o mesmo vale com o DriftCacheStore', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final drift = DriftCacheStore(db);
      final resposta = Completer<Object?>();
      final futuro = cachedFetch<Object?>(
        cache: drift,
        key: 'chave',
        fetch: () => resposta.future,
        parse: _identidade,
      );
      final limpeza = drift.clear();
      resposta.complete(<String, Object?>{'a': 1});
      await futuro;
      await limpeza;
      expect(await drift.read('chave'), isNull);
    });
  });

  group('clear', () {
    test('apaga todas as entradas', () async {
      await cache.write('a', '1');
      await cache.write('b', '2');
      await cache.clear();
      expect(await cache.read('a'), isNull);
      expect(await cache.read('b'), isNull);
    });

    test('depois do clear, offline não serve nada', () async {
      await semearCache();
      await cache.clear();
      await expectLater(
        cachedFetch<Object?>(
          cache: cache,
          key: 'chave',
          fetch: () async => throw _erro(AppErrorCode.offline),
          parse: _identidade,
        ),
        throwsA(isA<AppException>()),
      );
    });
  });
}
