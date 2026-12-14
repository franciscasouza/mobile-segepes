import 'dart:convert';

import '../cache/cache_store.dart';
import 'operacao.dart';

/// Guarda a fila de cada professor (por [dono]) no banco da fila, inteira
/// numa só escrita. Valores "confirmados" pelo servidor (aceitos antes de o
/// pacote ser baixado de novo) ficam junto, para que a próxima edição use a
/// base certa.
class FilaStore {
  FilaStore(this._store);

  final CacheStore _store;

  static String _chave(String dono) => 'fila:$dono';
  static String _chaveConfirmados(String dono) => 'confirmados:$dono';
  static String _chaveDono(int instituicaoId) => 'dono:$instituicaoId';

  Future<List<OperacaoFila>> ler(String dono) async {
    final e = await _store.read(_chave(dono));
    if (e == null) return const [];
    final lista = jsonDecode(e.json) as List<dynamic>;
    return [
      for (final o in lista) OperacaoFila.fromJson(o as Map<String, dynamic>),
    ];
  }

  Future<void> gravar(String dono, List<OperacaoFila> fila) => _store.write(
    _chave(dono),
    jsonEncode([for (final o in fila) o.toJson()]),
  );

  /// `{ "chamada:7001": { "valor": …, "em": iso } }`.
  Future<Map<String, dynamic>> lerConfirmados(String dono) async {
    final e = await _store.read(_chaveConfirmados(dono));
    if (e == null) return const {};
    return jsonDecode(e.json) as Map<String, dynamic>;
  }

  Future<void> gravarConfirmados(String dono, Map<String, dynamic> m) =>
      _store.write(_chaveConfirmados(dono), jsonEncode(m));

  /// Último dono conhecido nesta instituição (para lançar sem conexão,
  /// quando os dados da pessoa ainda não chegaram).
  Future<String?> ultimoDono(int instituicaoId) async =>
      (await _store.read(_chaveDono(instituicaoId)))?.json;

  Future<void> lembrarDono(int instituicaoId, String dono) =>
      _store.write(_chaveDono(instituicaoId), dono);
}
