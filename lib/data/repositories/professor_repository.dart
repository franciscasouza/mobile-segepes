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
    Future<void> Function(DateTime servidorEm)? aoReceberHoraDoServidor,
  }) : _api = api,
       _cache = cache,
       _agora = agora,
       _horaDoServidor = aoReceberHoraDoServidor;

  final ProfessorApi _api;
  final CacheStore _cache;
  final DateTime Function() _agora;
  final Future<void> Function(DateTime)? _horaDoServidor;

  ProfessorApi get api => _api;

  /// Guarda o `geradoEm` de uma resposta NOVA (nunca do cache) como a última
  /// hora do servidor, para a hora de captura da fila (guia §7).
  Future<Loaded<T>> _comHora<T>(
    Future<Loaded<T>> leitura,
    DateTime Function(T) geradoEm,
  ) async {
    final r = await leitura;
    if (!r.antigo) {
      try {
        await _horaDoServidor?.call(geradoEm(r.data));
      } on Object {
        // Sem a hora guardada, a captura usa a fonte do aparelho.
      }
    }
    return r;
  }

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

  Future<Loaded<DisciplinasProfessor>> disciplinas() => _comHora(
    _lido(
      'professor:disciplinas',
      _api.disciplinas,
      DisciplinasProfessor.fromJson,
    ),
    (d) => d.geradoEm,
  );

  Future<Loaded<PacoteDisciplina>> pacote(int disciplinaId) => _comHora(
    _lido(
      'professor:pacote:$disciplinaId',
      () => _api.pacote(disciplinaId),
      PacoteDisciplina.fromJson,
    ),
    (p) => p.geradoEm,
  );

  Future<Loaded<ResultadosDisciplina>> resultados(int disciplinaId) => _lido(
    'professor:resultados:$disciplinaId',
    () => _api.resultados(disciplinaId),
    ResultadosDisciplina.fromJson,
  );
}
