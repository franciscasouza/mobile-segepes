import 'dart:convert';
import 'dart:math';

import 'package:uuid/uuid.dart';

import '../models/sessao.dart';
import 'secure_store.dart';

/// Sessão local, id da instalação e chave do banco local, tudo no
/// armazenamento seguro.
///
/// - A sessão é um único JSON sob uma chave; `clear()` apaga só ela.
/// - `instalacaoId()` e `chaveBancoLocal()` são gerados uma vez e sobrevivem
///   a `clear()` (o cache é apagado, a chave não muda).
class SessionStore {
  SessionStore(this._store, {String Function()? uuidGenerator})
    : _uuid = uuidGenerator ?? (() => const Uuid().v4());

  static const chaveSessao = 'segepes.sessao';
  static const chaveInstalacao = 'segepes.instalacao_id';
  static const chaveBanco = 'segepes.banco_local_chave';

  final SecureKeyValueStore _store;
  final String Function() _uuid;

  Future<String>? _instalacaoId;
  Future<String>? _chaveBanco;

  /// Devolve a sessão salva ou `null`. Qualquer entrada ilegível (JSON
  /// inválido, formato inesperado) é apagada e vira `null`; nunca lança por
  /// conteúdo corrompido.
  Future<SessaoApp?> load() async {
    final texto = await _store.read(chaveSessao);
    if (texto == null) return null;
    try {
      final json = jsonDecode(texto) as Map<String, dynamic>;
      return SessaoApp.fromJson(json);
    } on FormatException {
      await _store.delete(chaveSessao);
      return null;
    } on TypeError {
      await _store.delete(chaveSessao);
      return null;
    }
  }

  Future<void> save(SessaoApp sessao) =>
      _store.write(chaveSessao, jsonEncode(sessao.toJson()));

  /// Apaga somente a sessão.
  Future<void> clear() => _store.delete(chaveSessao);

  /// UUID v4 estável (até 64 caracteres) gerado na primeira chamada.
  Future<String> instalacaoId() => _instalacaoId ??= _lerOuCriar(
    chaveInstalacao,
    _uuid,
    () => _instalacaoId = null,
  );

  /// 32 bytes aleatórios seguros, em base64, gerados na primeira chamada.
  Future<String> chaveBancoLocal() => _chaveBanco ??= _lerOuCriar(
    chaveBanco,
    _gerarChaveBanco,
    () => _chaveBanco = null,
  );

  /// Lê o valor; se ausente, gera e grava. Falhas não ficam em cache.
  Future<String> _lerOuCriar(
    String chave,
    String Function() gerar,
    void Function() descartarCache,
  ) async {
    try {
      final existente = await _store.read(chave);
      if (existente != null && existente.isNotEmpty) return existente;
      final novo = gerar();
      await _store.write(chave, novo);
      return novo;
    } catch (_) {
      descartarCache();
      rethrow;
    }
  }

  static String _gerarChaveBanco() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Encode(bytes);
  }
}
