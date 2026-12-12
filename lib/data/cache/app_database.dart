import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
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

/// Abre o banco criptografado (SQLCipher) no diretório de suporte do app.
///
/// A chave é a guardada no armazenamento seguro (32 bytes aleatórios). Se o
/// arquivo existir mas a chave não abri-lo (chave perdida, arquivo corrompido),
/// o arquivo é apagado e o banco é recriado: é só cache, o servidor tem tudo.
/// A chave nunca é registrada em log.
Future<QueryExecutor> abrirBancoCriptografado({required String chave}) async {
  final dir = await getApplicationSupportDirectory();
  return abrirBancoEm(File(p.join(dir.path, _nomeArquivo)), chave: chave);
}

/// Parte testável de [abrirBancoCriptografado]: abre [arquivo] com [chave] ou,
/// se não abrir, apaga e recria.
///
/// [exigirSqlcipher] (padrão `true`) faz a abertura falhar se a biblioteca
/// nativa não for SQLCipher (`pragma cipher_version` vazio); sem isso o SQLite
/// comum ignoraria a chave e gravaria o cache em claro. Só os testes de host
/// (SQLite comum) passam `false`. Essa falha NÃO apaga o arquivo.
Future<QueryExecutor> abrirBancoEm(
  File arquivo, {
  required String chave,
  bool exigirSqlcipher = true,
}) async {
  if (chave.isEmpty) {
    throw ArgumentError.value(
      '<oculta>',
      'chave',
      'A chave não pode ser vazia',
    );
  }
  await arquivo.parent.create(recursive: true);

  if (arquivo.existsSync() &&
      !_chaveAbreArquivo(arquivo.path, chave, exigirSqlcipher)) {
    await _apagarBanco(arquivo);
  }

  return NativeDatabase.createInBackground(
    arquivo,
    setup: _configurador(chave, exigirSqlcipher),
  );
}

/// Closure criada em escopo mínimo: é enviada ao isolate do banco e só pode
/// capturar valores simples.
void Function(sql.Database) _configurador(String chave, bool exigirSqlcipher) {
  return (db) => _prepararConexao(db, chave, exigirSqlcipher);
}

void _prepararConexao(sql.Database db, String chave, bool exigirSqlcipher) {
  if (exigirSqlcipher) _exigirSqlcipher(db);
  _aplicarChave(db, chave);
}

void _exigirSqlcipher(sql.Database db) {
  final versao = db.select('pragma cipher_version;');
  if (versao.isEmpty || '${versao.first.values.first}'.isEmpty) {
    throw StateError('SQLCipher indisponível: o cache local não será aberto.');
  }
}

/// `PRAGMA key` não aceita parâmetros: a chave vai no texto do comando. A
/// exceção do SQLite carrega o comando, então é trocada por uma sem a chave.
void _aplicarChave(sql.Database db, String chave) {
  final literal = "'${chave.replaceAll("'", "''")}'";
  try {
    db.execute('pragma key = $literal;');
  } on sql.SqliteException {
    throw StateError('Falha ao aplicar a chave do banco local.');
  }
}

/// `true` se [caminho] abre com [chave] (leitura de `sqlite_master`). Com a
/// chave errada ou arquivo corrompido o SQLite falha com "file is not a
/// database"; só [sql.SqliteException] conta como "não abre".
bool _chaveAbreArquivo(String caminho, String chave, bool exigirSqlcipher) {
  final sql.Database db;
  try {
    db = sql.sqlite3.open(caminho);
  } on sql.SqliteException {
    return false;
  }
  try {
    _prepararConexao(db, chave, exigirSqlcipher);
    db.select('select count(*) from sqlite_master;');
    return true;
  } on sql.SqliteException {
    return false;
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
