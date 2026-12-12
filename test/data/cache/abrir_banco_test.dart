import 'dart:convert';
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
// A chave do app é base64 de 32 bytes aleatórios; o banco usa a forma crua
// `x'<64 hex>'` (sem PBKDF2).
final _chaveA = base64Encode(List<int>.generate(32, (i) => i));
final _chaveB = base64Encode(List<int>.generate(32, (i) => 255 - i));

String _hex(String chaveBase64) =>
    base64Decode(chaveBase64)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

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

  test(
    'a chave é aplicada na forma crua x\'<hex>\' (e não como senha)',
    () async {
      await gravarEFechar(_chaveA, 'k', 'v1');

      final cru = sql.sqlite3.open(arquivo.path)
        ..execute('pragma key = "x\'${_hex(_chaveA)}\'";');
      expect(cru.select('select count(*) from sqlite_master;'), isNotEmpty);
      cru.close();

      // Como senha (texto base64), com derivação PBKDF2, o arquivo não abre.
      final senha = sql.sqlite3.open(arquivo.path)
        ..execute("pragma key = '$_chaveA';");
      expect(
        () => senha.select('select count(*) from sqlite_master;'),
        throwsA(isA<sql.SqliteException>()),
      );
      senha.close();
    },
  );

  test(
    'chave diferente na forma crua recria; a original deixa de abrir',
    () async {
      await gravarEFechar(_chaveA, 'k', 'v1');
      expect(await lerEFechar(_chaveB, 'k'), isNull);
      // O arquivo agora é da chave B: com a A, recria de novo.
      expect(await lerEFechar(_chaveA, 'k'), isNull);
    },
  );

  group('chave inválida é recusada sem tocar no arquivo e sem eco', () {
    final invalidas = <String, String>{
      'vazia': '',
      'não é base64': 'isto nao e base64 !!! com aspas \' e espacos',
      '16 bytes': base64Encode(List<int>.filled(16, 9)),
      '33 bytes': base64Encode(List<int>.filled(33, 9)),
    };
    for (final e in invalidas.entries) {
      test(e.key, () async {
        await gravarEFechar(_chaveA, 'k', 'v1');
        Object? erro;
        try {
          await abrirBancoEm(arquivo, chave: e.value);
        } on Object catch (ex) {
          erro = ex;
        }
        expect(erro, isA<ArgumentError>());
        if (e.value.isNotEmpty) {
          expect(erro.toString(), isNot(contains(e.value)));
        }
        expect((await lerEFechar(_chaveA, 'k'))?.json, 'v1');
      });
    }
  });

  test(
    'erro transitório (BUSY) NÃO apaga o banco: relança e mantém os dados',
    () async {
      await gravarEFechar(_chaveA, 'k', 'v1');

      // Outra conexão segura o lock exclusivo: a sondagem recebe SQLITE_BUSY.
      final outra = sql.sqlite3.open(arquivo.path)
        ..execute('pragma key = "x\'${_hex(_chaveA)}\'";')
        ..execute('begin exclusive;');
      Object? erro;
      try {
        await abrirBancoEm(arquivo, chave: _chaveA);
      } on Object catch (ex) {
        erro = ex;
      } finally {
        outra
          ..execute('rollback;')
          ..close();
      }

      expect(erro, isA<sql.SqliteException>());
      expect((erro! as sql.SqliteException).resultCode, 5);
      expect(arquivo.existsSync(), isTrue);
      expect((await lerEFechar(_chaveA, 'k'))?.json, 'v1');
    },
  );

  group('deveRecriar (só banco ilegível é recriado)', () {
    test('NOTADB (26) e CORRUPT (11) recriam', () {
      expect(deveRecriar(26), isTrue);
      expect(deveRecriar(11), isTrue);
    });

    test('qualquer outro código primário não recria', () {
      for (var codigo = 0; codigo <= 100; codigo++) {
        if (codigo == 26 || codigo == 11) continue;
        expect(deveRecriar(codigo), isFalse, reason: 'código $codigo');
      }
    });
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
