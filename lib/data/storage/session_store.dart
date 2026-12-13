import 'dart:convert';
import 'dart:math';

import 'package:uuid/uuid.dart';

import '../models/sessao.dart';
import 'marca_de_instalacao.dart';
import 'secure_store.dart';

/// Sessão local, id da instalação e chave do banco local, tudo no
/// armazenamento seguro.
///
/// - A sessão é um único JSON sob uma chave; `clear()` apaga só ela.
/// - `instalacaoId()` e `chaveBancoLocal()` são gerados uma vez e sobrevivem
///   a `clear()` (o cache é apagado, a chave não muda).
/// - Instalação nova: com uma [MarcaDeInstalacao], a primeira operação do
///   processo confere a marca; se ela não existe (app recém-instalado ou
///   reinstalado), apaga a sessão, o id da instalação e a chave do banco que
///   tenham sobrado no armazenamento seguro (o Keychain do iOS sobrevive à
///   desinstalação) e só então grava a marca. Roda uma vez por processo,
///   antes de qualquer leitura ou escrita.
class SessionStore {
  SessionStore(this._store, {String Function()? uuidGenerator, this._marca})
    : _uuid = uuidGenerator ?? (() => const Uuid().v4());

  static const chaveSessao = 'segepes.sessao';
  static const chaveInstalacao = 'segepes.instalacao_id';
  static const chaveBanco = 'segepes.banco_local_chave';

  final SecureKeyValueStore _store;
  final String Function() _uuid;
  final MarcaDeInstalacao? _marca;

  Future<String>? _instalacaoId;
  Future<String>? _chaveBanco;
  Future<void>? _preparo;
  bool _preparado = false;

  /// Uma vez por processo (single-flight). Nunca lança:
  /// - falha ao consultar a marca: não apaga nada (melhor que deslogar a cada
  ///   abertura por um erro de disco);
  /// - falha ao apagar: não grava a marca, para tentar de novo na próxima
  ///   abertura.
  ///
  /// Devolve `null` quando não há o que esperar (sem marca ou já feito): as
  /// operações seguem sem um `await` a mais.
  Future<void>? _prepararInstalacao() {
    final marca = _marca;
    if (marca == null || _preparado) return null;
    return _preparo ??= () async {
      try {
        if (await marca.existe()) return;
      } catch (_) {
        return;
      }
      try {
        await _store.delete(chaveSessao);
        await _store.delete(chaveInstalacao);
        await _store.delete(chaveBanco);
        await marca.marcar();
      } catch (_) {
        // Fica para a próxima abertura.
      }
    }().whenComplete(() => _preparado = true);
  }

  /// Devolve a sessão salva ou `null`. Qualquer entrada ilegível (JSON
  /// inválido, formato inesperado) é apagada e vira `null`; nunca lança por
  /// conteúdo corrompido.
  Future<SessaoApp?> load() async {
    final preparo = _prepararInstalacao();
    if (preparo != null) await preparo;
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

  Future<void> save(SessaoApp sessao) async {
    final preparo = _prepararInstalacao();
    if (preparo != null) await preparo;
    await _store.write(chaveSessao, jsonEncode(sessao.toJson()));
  }

  /// Apaga somente a sessão.
  Future<void> clear() async {
    final preparo = _prepararInstalacao();
    if (preparo != null) await preparo;
    await _store.delete(chaveSessao);
  }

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
    final preparo = _prepararInstalacao();
    if (preparo != null) await preparo;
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
