import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/dio_factory.dart';
import 'package:segepes_app/data/api/professor_api.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/repositories/professor_repository.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_aluno_repository.dart' show fixtureJson;
import '../../support/fake_http_adapter.dart';
import '../../support/fake_secure_store.dart';

const _base = 'https://api.exemplo.test/api/app/v1';

Map<String, Object?> _contexto() => {
  'instituicaoId': 7,
  'nomeInstituicao': 'Escola X',
  'perfil': 'Professor',
};

Map<String, Object?> _envelope(Object? data) => {'success': true, 'data': data};

Future<
  ({
    FakeHttpAdapter adapter,
    ProfessorRepository repo,
    InMemoryCacheStore cache,
  })
>
_criar(Map<String, List<FakeResponse>> rotas) async {
  final adapter = FakeHttpAdapter(rotas);
  final sessions = SessionStore(InMemorySecureStore());
  await sessions.save(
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
  final dio = buildAuthedDio(
    baseUrl: _base,
    sessions: sessions,
    refresh: (_, _) async => throw StateError('sem refresh neste teste'),
    onSessionExpired: () {},
    adapter: adapter,
    delay: (_) async {},
  );
  final cache = InMemoryCacheStore(agora: () => DateTime.utc(2026, 12, 14, 12));
  final repo = ProfessorRepository(
    api: ProfessorApi(dio),
    cache: cache,
    agora: () => DateTime.utc(2026, 12, 14, 12),
  );
  return (adapter: adapter, repo: repo, cache: cache);
}

void main() {
  test('disciplinas desembrulha data e grava no cache', () async {
    final a = await _criar({
      'GET professor/disciplinas': [
        FakeResponse.json(
          200,
          _envelope(fixtureJson('professor_disciplinas.json')),
        ),
      ],
    });
    final r = await a.repo.disciplinas();
    expect(r.antigo, isFalse);
    expect(r.data.disciplinas, hasLength(2));
    expect(await a.cache.read('professor:disciplinas'), isNotNull);
  });

  test('pacote é guardado inteiro por disciplina e servido offline', () async {
    final a = await _criar({
      'GET professor/disciplinas/301/pacote': [
        FakeResponse.json(200, _envelope(fixtureJson('professor_pacote.json'))),
        const FakeResponse.transportFailure(),
      ],
    });
    await a.repo.pacote(301);
    final entrada = await a.cache.read('professor:pacote:301');
    expect(jsonDecode(entrada!.json), fixtureJson('professor_pacote.json'));

    final offline = await a.repo.pacote(301);
    expect(offline.antigo, isTrue);
    expect(offline.data.aulas, hasLength(2));
  });

  test('404 no pacote não serve cache (sobe o erro)', () async {
    final a = await _criar({
      'GET professor/disciplinas/301/pacote': [
        FakeResponse.json(200, _envelope(fixtureJson('professor_pacote.json'))),
        FakeResponse.json(404, {
          'success': false,
          'code': 'NAO_ENCONTRADO',
          'message': 'Não encontrado.',
        }),
      ],
    });
    await a.repo.pacote(301);
    await expectLater(
      a.repo.pacote(301),
      throwsA(
        isA<AppException>().having(
          (e) => e.code,
          'code',
          AppErrorCode.naoEncontrado,
        ),
      ),
    );
  });

  test('resultados usa a rota e a chave da disciplina', () async {
    final a = await _criar({
      'GET professor/disciplinas/301/resultados': [
        FakeResponse.json(
          200,
          _envelope(fixtureJson('professor_resultados.json')),
        ),
      ],
    });
    final r = await a.repo.resultados(301);
    expect(r.data.alunos, hasLength(2));
    expect(await a.cache.read('professor:resultados:301'), isNotNull);
  });
}
