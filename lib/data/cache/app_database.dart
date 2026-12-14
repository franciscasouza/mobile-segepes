import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

part 'app_database.g.dart';

/// Cache de leitura do aluno: uma linha por chave, com o JSON já desembrulhado
/// e o instante em que o servidor respondeu.
@DataClassName('CacheRow')
class CacheEntries extends Table {
  TextColumn get key => text()();
  TextColumn get json => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [CacheEntries])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  /// Texto ISO-8601 em vez de segundos inteiros: preserva os milissegundos do
  /// `fetchedAt` ("atualizado em" mostra o instante gravado, sem arredondar).
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

const _nomeArquivo = 'segepes_cache.db';
const _nomeArquivoFila = 'segepes_fila.db';

/// Banco da fila offline do professor (e da última hora do servidor): mesma
/// tabela chave/JSON e mesma chave de criptografia do cache, mas em OUTRO
/// arquivo, que o login, o logout e a troca de contexto não apagam (o guia
/// da API manda preservar a fila).
Future<QueryExecutor> abrirBancoDaFila({required String chave}) async {
  final dir = await getApplicationSupportDirectory();
  return abrirBancoEm(File(p.join(dir.path, _nomeArquivoFila)), chave: chave);
}

/// Abre o banco criptografado (SQLCipher) no diretório de suporte do app.
///
/// [chave] é a guardada no armazenamento seguro: base64 de 32 bytes
/// aleatórios. Se o arquivo existir mas não abrir com ela (chave perdida,
/// arquivo ilegível), é apagado e o banco é recriado: é só cache, o servidor
/// tem tudo. Erros transitórios (arquivo ocupado, disco, memória) NÃO apagam
/// nada. A chave nunca é registrada em log.
Future<QueryExecutor> abrirBancoCriptografado({required String chave}) async {
  final dir = await getApplicationSupportDirectory();
  return abrirBancoEm(File(p.join(dir.path, _nomeArquivo)), chave: chave);
}

/// Apaga o arquivo do banco da fila (só quando ele não abre).
Future<void> apagarBancoDaFila() async {
  final dir = await getApplicationSupportDirectory();
  await apagarBancoEm(File(p.join(dir.path, _nomeArquivoFila)));
}

/// Apaga o arquivo do banco local (e `-wal`, `-shm`, `-journal`) pelo
/// CAMINHO, sem abrir nem precisar de chave. Usado quando o banco não abre: o
/// cache de um usuário não pode sobreviver ao próximo. Lança se não conseguir.
Future<void> apagarBancoCriptografado() async {
  final dir = await getApplicationSupportDirectory();
  await apagarBancoEm(File(p.join(dir.path, _nomeArquivo)));
}

/// Parte testável de [apagarBancoCriptografado]. Idempotente.
@visibleForTesting
Future<void> apagarBancoEm(File arquivo) => _apagarBanco(arquivo);

/// Parte testável de [abrirBancoCriptografado]: abre [arquivo] com [chave] ou,
/// se o arquivo for ilegível com ela, apaga e recria.
///
/// A abertura sempre exige SQLCipher (`pragma cipher_version` não vazio): com
/// o SQLite comum a chave seria ignorada e o cache gravado em claro. Essa
/// falha não apaga o arquivo.
@visibleForTesting
Future<QueryExecutor> abrirBancoEm(
  File arquivo, {
  required String chave,
}) async {
  final chaveHex = _chaveParaHex(chave);
  await arquivo.parent.create(recursive: true);

  if (arquivo.existsSync() && !_chaveAbreArquivo(arquivo.path, chaveHex)) {
    await _apagarBanco(arquivo);
  }

  return NativeDatabase.createInBackground(
    arquivo,
    setup: _configurador(chaveHex),
  );
}

/// Só estes erros do SQLite significam "o arquivo não é legível com esta
/// chave": `SQLITE_NOTADB` (26: chave errada ou banco em claro) e
/// `SQLITE_CORRUPT` (11). Qualquer outro (BUSY, LOCKED, IOERR, FULL, NOMEM,
/// CANTOPEN...) é transitório ou de ambiente e não justifica apagar o cache.
@visibleForTesting
bool deveRecriar(int resultCode) => resultCode == 26 || resultCode == 11;

/// Base64 de 32 bytes -> 64 caracteres hexadecimais. A mensagem de erro não
/// inclui a chave.
String _chaveParaHex(String chaveBase64) {
  final List<int> bytes;
  try {
    bytes = base64Decode(chaveBase64);
  } on FormatException {
    throw ArgumentError('A chave do banco local deve ser base64 de 32 bytes.');
  }
  if (bytes.length != 32) {
    throw ArgumentError('A chave do banco local deve ser base64 de 32 bytes.');
  }
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Closure criada em escopo mínimo: é enviada ao isolate do banco e só pode
/// capturar valores simples.
void Function(sql.Database) _configurador(String chaveHex) {
  return (db) => _prepararConexao(db, chaveHex);
}

void _prepararConexao(sql.Database db, String chaveHex) {
  _exigirSqlcipher(db);
  _aplicarChave(db, chaveHex);
}

void _exigirSqlcipher(sql.Database db) {
  final versao = db.select('pragma cipher_version;');
  if (versao.isEmpty || '${versao.first.values.first}'.isEmpty) {
    throw StateError('SQLCipher indisponível: o cache local não será aberto.');
  }
}

/// Forma crua do SQLCipher (`x'<64 hex>'`): usa os 32 bytes direto como chave,
/// sem PBKDF2. `PRAGMA key` não aceita parâmetros; a exceção do SQLite carrega
/// o comando, então é trocada por uma sem a chave.
void _aplicarChave(sql.Database db, String chaveHex) {
  try {
    db.execute('pragma key = "x\'$chaveHex\'";');
  } on sql.SqliteException {
    throw StateError('Falha ao aplicar a chave do banco local.');
  }
}

/// `true` se [caminho] abre com a chave (leitura de `sqlite_master`); `false`
/// só quando o SQLite diz que o arquivo é ilegível ([deveRecriar]). Qualquer
/// outro erro é relançado e o arquivo fica como está.
bool _chaveAbreArquivo(String caminho, String chaveHex) {
  final sql.Database db;
  try {
    db = sql.sqlite3.open(caminho);
  } on sql.SqliteException catch (e) {
    if (deveRecriar(e.resultCode)) return false;
    rethrow;
  }
  try {
    _prepararConexao(db, chaveHex);
    db.select('select count(*) from sqlite_master;');
    return true;
  } on sql.SqliteException catch (e) {
    if (deveRecriar(e.resultCode)) return false;
    rethrow;
  } finally {
    db.close();
  }
}

Future<void> _apagarBanco(File arquivo) async {
  for (final sufixo in const ['', '-wal', '-shm', '-journal']) {
    final f = File('${arquivo.path}$sufixo');
    if (f.existsSync()) await f.delete();
  }
}
