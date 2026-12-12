import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segepes_app/data/cache/app_database.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('segepes_apagar_banco_');
  });
  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test(
    'apaga o banco e os arquivos -wal, -shm e -journal, sem usar chave',
    () async {
      final base = p.join(dir.path, 'segepes_cache.db');
      for (final s in const ['', '-wal', '-shm', '-journal']) {
        File('$base$s').writeAsStringSync('dado');
      }
      final outro = File(p.join(dir.path, 'outro.txt'))..writeAsStringSync('x');

      await apagarBancoEm(File(base));

      for (final s in const ['', '-wal', '-shm', '-journal']) {
        expect(File('$base$s').existsSync(), isFalse, reason: s);
      }
      expect(outro.existsSync(), isTrue);
    },
  );

  test('tolera arquivos ausentes e é idempotente', () async {
    final base = File(p.join(dir.path, 'segepes_cache.db'));
    await apagarBancoEm(base);
    await apagarBancoEm(base);
  });
}
