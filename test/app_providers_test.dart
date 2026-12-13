import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/repositories/solicitacao_arquivo_store.dart';
import 'package:segepes_app/data/storage/marca_de_instalacao.dart';

import 'support/fake_http_adapter.dart';
import 'support/fake_secure_store.dart';

class _CacheQueFalha extends InMemoryCacheStore {
  @override
  Future<void> clear() async {
    await super.clear();
    throw StateError('disco');
  }
}

class _PdfQueFalha extends SolicitacaoArquivoStore {
  @override
  Future<void> limpar() async {
    throw const FormatException('disco');
  }
}

Map<String, Object?> _contexto() => {
  'instituicaoId': 7,
  'nomeInstituicao': 'Escola X',
  'perfil': 'Aluno',
};

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('segepes_providers_test_');
  });
  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  ProviderContainer criar(CacheStore cache, {List<Override> extra = const []}) {
    final c = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(cache),
        solicitacaoArquivoStoreProvider.overrideWithValue(
          SolicitacaoArquivoStore(temporario: () async => temp),
        ),
        ...extra,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  File pdf() => File(p.join(temp.path, 'solicitacoes', 'solicitacao_1.pdf'));

  test('limparCaches apaga o cache de dados E os PDFs', () async {
    final cache = InMemoryCacheStore();
    final c = criar(cache);
    await cache.write('aluno:boletim:default', '{}');
    await c
        .read(solicitacaoArquivoStoreProvider)
        .salvar(1, <int>[37].asBytes, geracaoEsperada: 0);

    await c.read(limparCachesProvider)();

    expect(await cache.read('aluno:boletim:default'), isNull);
    expect(pdf().existsSync(), isFalse);
    expect(cache.geracao, 1);
  });

  test('se o cache falhar, o PDF ainda é apagado e o erro sobe', () async {
    final c = criar(_CacheQueFalha());
    await c
        .read(solicitacaoArquivoStoreProvider)
        .salvar(1, <int>[37].asBytes, geracaoEsperada: 0);

    await expectLater(c.read(limparCachesProvider)(), throwsStateError);

    expect(pdf().existsSync(), isFalse);
  });

  test(
    'se o armazenamento de PDF falhar, o cache é apagado e o erro sobe',
    () async {
      final cache = InMemoryCacheStore();
      final c = ProviderContainer(
        overrides: [
          cacheStoreProvider.overrideWithValue(cache),
          solicitacaoArquivoStoreProvider.overrideWithValue(_PdfQueFalha()),
        ],
      );
      addTearDown(c.dispose);
      await cache.write('aluno:turmas', '[]');

      await expectLater(
        c.read(limparCachesProvider)(),
        throwsA(isA<FormatException>()),
      );

      expect(await cache.read('aluno:turmas'), isNull);
    },
  );

  test('se os dois falharem, o primeiro erro (cache) é o que sobe', () async {
    final c = ProviderContainer(
      overrides: [
        cacheStoreProvider.overrideWithValue(_CacheQueFalha()),
        solicitacaoArquivoStoreProvider.overrideWithValue(_PdfQueFalha()),
      ],
    );
    addTearDown(c.dispose);
    await expectLater(c.read(limparCachesProvider)(), throwsStateError);
  });

  test('os repositórios usam o Dio autenticado e o cache injetado', () async {
    final adapter = FakeHttpAdapter({
      'GET aluno/turmas': [
        FakeResponse.json(200, {'success': true, 'data': <Object?>[]}),
      ],
    });
    final cache = InMemoryCacheStore();
    final c = criar(
      cache,
      extra: [
        secureStoreProvider.overrideWithValue(InMemorySecureStore()),
        httpAdapterProvider.overrideWithValue(adapter),
        envProvider.overrideWithValue('https://api.exemplo.test/api/app/v1'),
      ],
    );
    await c
        .read(sessionStoreProvider)
        .save(
          SessaoApp.fromJson({
            'accessToken': 'access-1',
            'accessTokenExpiraEm': '2026-12-12T03:15:00Z',
            'refreshToken': 'refresh-1',
            'refreshTokenExpiraEm': '2027-01-11T03:00:00Z',
            'deveTrocarSenha': false,
            'contextoAtual': _contexto(),
            'contextosDisponiveis': [_contexto()],
          }),
        );

    final r = await c.read(alunoRepositoryProvider).turmas();

    expect(r.data, isEmpty);
    expect(await cache.read('aluno:turmas'), isNotNull);
    expect(
      adapter.authorizationsFor('GET aluno/turmas').single,
      'Bearer access-1',
    );
    expect(c.read(notificacoesRepositoryProvider), isNotNull);
  });

  test('sessionStoreProvider usa a marca de instalação: sem ela, a sessão '
      'que sobrou de outra instalação é apagada', () async {
    final secure = InMemorySecureStore();
    secure.values['segepes.sessao'] = '{"sobra":"de outra instalacao"}';
    secure.values['segepes.instalacao_id'] = 'id-antigo';
    final c = criar(
      InMemoryCacheStore(),
      extra: [
        secureStoreProvider.overrideWithValue(secure),
        marcaDeInstalacaoProvider.overrideWithValue(
          ArquivoMarcaDeInstalacao(diretorio: () async => temp),
        ),
      ],
    );

    final id = await c.read(sessionStoreProvider).instalacaoId();

    expect(id, isNot('id-antigo'));
    expect(secure.values.containsKey('segepes.sessao'), isFalse);
    expect(
      await ArquivoMarcaDeInstalacao(diretorio: () async => temp).existe(),
      isTrue,
    );
  });

  test('sem marca configurada (padrão dos testes) nada é apagado', () async {
    final secure = InMemorySecureStore();
    secure.values['segepes.instalacao_id'] = 'id-antigo';
    final c = criar(
      InMemoryCacheStore(),
      extra: [secureStoreProvider.overrideWithValue(secure)],
    );
    expect(await c.read(sessionStoreProvider).instalacaoId(), 'id-antigo');
  });
}

extension on List<int> {
  Uint8List get asBytes => Uint8List.fromList(this);
}
