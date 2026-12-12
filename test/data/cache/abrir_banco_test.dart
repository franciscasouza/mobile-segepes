import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segepes_app/data/cache/app_database.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

// Estes testes rodam contra o SQLCipher que o build hook de package:sqlite3
// empacota (pubspec: hooks.user_defines.sqlite3.source = sqlcipher), não contra
// o SQLite do sistema. Só a abertura real no aparelho (Task 18) fica de fora.
const _chaveA = 'chave-de-teste-A-0000000000000000000000000000';
const _chaveB = 'chave-de-teste-B-1111111111111111111111111111';

void main() {
  late Directory tmp;
  late File arquivo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('segepes_cache_test_');
    arquivo = File(p.join(tmp.path, 'sub', 'segepes_cache.db'));
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<void> gravarEFechar(String chave, String k, String v) async {
    final db = AppDatabase(await abrirBancoEm(arquivo, chave: chave));
    await DriftCacheStore(db).write(k, v);
    await db.close();
  }

  Future<CacheEntry?> lerEFechar(String chave, String k) async {
    final db = AppDatabase(await abrirBancoEm(arquivo, chave: chave));
    final e = await DriftCacheStore(db).read(k);
    await db.close();
    return e;
  }

  test('o ambiente de teste usa SQLCipher (não o SQLite do sistema)', () {
    final db = sql.sqlite3.openInMemory();
    addTearDown(db.close);
    expect(db.select('pragma cipher_version;'), isNotEmpty);
  });

  test('cria o diretório e o arquivo, e grava criptografado', () async {
    await gravarEFechar(_chaveA, 'k', 'valor-em-claro-nao-pode-aparecer');

    expect(arquivo.existsSync(), isTrue);
    final bytes = arquivo.readAsBytesSync();
    expect(bytes.length, greaterThan(100));
    // Cabeçalho do SQLite comum: um banco cifrado não o tem.
    expect(
      String.fromCharCodes(bytes.sublist(0, 15)),
      isNot(startsWith('SQLite format 3')),
    );
    expect(_contem(bytes, 'valor-em-claro-nao-pode-aparecer'), isFalse);
  });

  test('reabrir com a mesma chave preserva os dados', () async {
    await gravarEFechar(_chaveA, 'k', 'v1');
    final e = await lerEFechar(_chaveA, 'k');
    expect(e?.json, 'v1');
  });

  test('chave errada: apaga o arquivo e recria vazio, sem lançar', () async {
    await gravarEFechar(_chaveA, 'k', 'v1');

    final e = await lerEFechar(_chaveB, 'k');
    expect(e, isNull);

    // O banco recriado já pertence à chave nova.
    await gravarEFechar(_chaveB, 'k2', 'v2');
    expect((await lerEFechar(_chaveB, 'k2'))?.json, 'v2');
  });

  test('chave errada remove também -wal e -shm', () async {
    await gravarEFechar(_chaveA, 'k', 'v1');
    final wal = File('${arquivo.path}-wal')..writeAsBytesSync([1, 2, 3]);
    final shm = File('${arquivo.path}-shm')..writeAsBytesSync([1, 2, 3]);

    expect(await lerEFechar(_chaveB, 'k'), isNull);
    expect(wal.existsSync() && wal.lengthSync() == 3, isFalse);
    expect(shm.existsSync() && shm.lengthSync() == 3, isFalse);
  });

  test('arquivo corrompido (não é banco): recria sem lançar', () async {
    arquivo.parent.createSync(recursive: true);
    arquivo.writeAsBytesSync(Uint8List.fromList(List.filled(4096, 7)));

    expect(await lerEFechar(_chaveA, 'k'), isNull);
    await gravarEFechar(_chaveA, 'k', 'v');
    expect((await lerEFechar(_chaveA, 'k'))?.json, 'v');
  });

  test('banco antigo sem criptografia: recria em vez de lançar', () async {
    arquivo.parent.createSync(recursive: true);
    sql.sqlite3.open(arquivo.path)
      ..execute('create table t (a text);')
      ..execute("insert into t values ('x');")
      ..close();

    expect(await lerEFechar(_chaveA, 'k'), isNull);
    await gravarEFechar(_chaveA, 'k', 'v');
    expect((await lerEFechar(_chaveA, 'k'))?.json, 'v');
  });

  test('chave com aspas simples funciona', () async {
    const chave = "a'b''c";
    await gravarEFechar(chave, 'k', 'v1');
    expect((await lerEFechar(chave, 'k'))?.json, 'v1');
  });

  test('chave vazia é recusada sem tocar no arquivo', () async {
    await gravarEFechar(_chaveA, 'k', 'v1');
    await expectLater(
      abrirBancoEm(arquivo, chave: ''),
      throwsA(isA<ArgumentError>()),
    );
    expect((await lerEFechar(_chaveA, 'k'))?.json, 'v1');
  });

  test('a mensagem do erro de chave vazia não revela a chave', () async {
    try {
      await abrirBancoEm(arquivo, chave: '');
      fail('deveria lançar');
    } on ArgumentError catch (e) {
      expect(e.toString(), isNot(contains(_chaveA)));
    }
  });
}

bool _contem(Uint8List bytes, String texto) {
  final alvo = texto.codeUnits;
  for (var i = 0; i <= bytes.length - alvo.length; i++) {
    var ok = true;
    for (var j = 0; j < alvo.length; j++) {
      if (bytes[i + j] != alvo[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}
