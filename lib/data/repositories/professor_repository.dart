// ignore_for_file: prefer_initializing_formals
import '../api/api_chamada.dart';
import '../api/professor_api.dart';
import '../cache/cache_store.dart';
import '../cache/cached_fetch.dart';
import '../models/professor.dart';

/// Leituras do professor com o cache criptografado (o mesmo do aluno, que é
/// apagado no login, no logout e na troca de contexto).
///
/// O pacote é gravado inteiro por disciplina, substituindo o anterior numa
/// só escrita. O dado antigo só sai do cache sem conexão, em `5xx` ou em
/// manutenção (ver `cachedFetch`). Lança sempre `AppException`.
///
/// Atenção (contrato §9): um `404` no pacote pode ser passageiro; quem trata
/// a fila offline (etapa 2) não apaga nada por causa dele.
class ProfessorRepository {
  ProfessorRepository({
    required ProfessorApi api,
    required CacheStore cache,
    DateTime Function() agora = DateTime.now,
  }) : _api = api,
       _cache = cache,
       _agora = agora;

  final ProfessorApi _api;
  final CacheStore _cache;
  final DateTime Function() _agora;

  Future<Loaded<T>> _lido<T>(
    String chave,
    Future<Object?> Function() buscar,
    T Function(Map<String, dynamic> json) ler,
  ) => cachedFetch<T>(
    cache: _cache,
    key: chave,
    fetch: buscar,
    parse: (json) => lerObjeto(json, ler),
    agora: _agora,
  );

  Future<Loaded<DisciplinasProfessor>> disciplinas() => _lido(
    'professor:disciplinas',
    _api.disciplinas,
    DisciplinasProfessor.fromJson,
  );

  Future<Loaded<PacoteDisciplina>> pacote(int disciplinaId) => _lido(
    'professor:pacote:$disciplinaId',
    () => _api.pacote(disciplinaId),
    PacoteDisciplina.fromJson,
  );

  Future<Loaded<ResultadosDisciplina>> resultados(int disciplinaId) => _lido(
    'professor:resultados:$disciplinaId',
    () => _api.resultados(disciplinaId),
    ResultadosDisciplina.fromJson,
  );
}
