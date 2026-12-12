import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/repositories/solicitacao_arquivo_store.dart';

Uint8List _bytes(String texto) => Uint8List.fromList(texto.codeUnits);

void main() {
  late Directory temp;
  late SolicitacaoArquivoStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('segepes_pdf_test_');
    store = SolicitacaoArquivoStore(temporario: () async => temp);
  });

  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('salvar cria solicitacoes/solicitacao_<id>.pdf com os bytes', () async {
    final f = await store.salvar(9001, _bytes('%PDF-1.4 a'));

    expect(f.path, p.join(temp.path, 'solicitacoes', 'solicitacao_9001.pdf'));
    expect(f.existsSync(), isTrue);
    expect(await f.readAsBytes(), _bytes('%PDF-1.4 a'));
  });

  test('salvar duas vezes na mesma solicitação sobrescreve', () async {
    await store.salvar(5, _bytes('antigo'));
    final f = await store.salvar(5, _bytes('novo'));

    expect(await f.readAsBytes(), _bytes('novo'));
    expect(Directory(p.join(temp.path, 'solicitacoes')).listSync().length, 1);
  });

  test('limpar remove o diretório inteiro', () async {
    final f = await store.salvar(1, _bytes('x'));
    await store.salvar(2, _bytes('y'));

    await store.limpar();

    expect(f.existsSync(), isFalse);
    expect(Directory(p.join(temp.path, 'solicitacoes')).existsSync(), isFalse);
    expect(temp.existsSync(), isTrue);
  });

  test('limpar é idempotente e tolera diretório inexistente', () async {
    await store.limpar();
    await store.limpar();
    await store.salvar(1, _bytes('x'));
    await store.limpar();
    await store.limpar();
  });

  test('limpar concorrente não falha', () async {
    await store.salvar(1, _bytes('x'));
    await Future.wait([store.limpar(), store.limpar(), store.limpar()]);
    expect(Directory(p.join(temp.path, 'solicitacoes')).existsSync(), isFalse);
  });

  test('depois de limpar, salvar volta a funcionar', () async {
    await store.salvar(1, _bytes('x'));
    await store.limpar();
    final f = await store.salvar(1, _bytes('y'));
    expect(await f.readAsBytes(), _bytes('y'));
  });

  test('cada limpar incrementa a geração', () async {
    final g0 = store.geracao;
    final a = store.limpar();
    expect(store.geracao, g0 + 1); // síncrono, antes de qualquer espera
    await a;
    await store.limpar();
    expect(store.geracao, g0 + 2);
  });

  test('salvar com geração antiga não grava e lança sessaoInvalida', () async {
    final g = store.geracao;
    await store.limpar();

    await expectLater(
      store.salvar(7, _bytes('x'), geracaoEsperada: g),
      throwsA(
        isA<AppException>().having(
          (e) => e.code,
          'code',
          AppErrorCode.sessaoInvalida,
        ),
      ),
    );
    expect(
      File(p.join(temp.path, 'solicitacoes', 'solicitacao_7.pdf')).existsSync(),
      isFalse,
    );
  });

  test('limpar durante a gravação não deixa o arquivo para trás', () async {
    final g = store.geracao;
    final salvando = store.salvar(7, _bytes('x' * 100000), geracaoEsperada: g);
    final limpando = store.limpar();

    await expectLater(salvando, throwsA(isA<AppException>()));
    await limpando;
    expect(
      File(p.join(temp.path, 'solicitacoes', 'solicitacao_7.pdf')).existsSync(),
      isFalse,
    );
  });
}
