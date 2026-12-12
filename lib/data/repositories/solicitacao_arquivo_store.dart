import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/errors/app_exception.dart';

/// PDFs baixados das solicitações, em arquivo temporário privado do app:
/// `<temp>/solicitacoes/solicitacao_<id>.pdf`. Nunca entra no cache de dados.
/// Apagado no logout e na troca de contexto (`limpar`).
class SolicitacaoArquivoStore {
  SolicitacaoArquivoStore({Future<Directory> Function()? temporario})
    : _temporario = temporario ?? getTemporaryDirectory;

  static const _subdiretorio = 'solicitacoes';

  final Future<Directory> Function() _temporario;

  /// Incrementado por TODO [limpar]. Quem grava depois de uma espera (rede)
  /// captura o valor antes e passa em `geracaoEsperada`: se mudou, o arquivo
  /// pertence a uma sessão/contexto que acabou e não é gravado.
  int get geracao => _geracao;
  int _geracao = 0;

  Future<Directory> _diretorio() async =>
      Directory(p.join((await _temporario()).path, _subdiretorio));

  AppException _encerrada() => const AppException(
    code: AppErrorCode.sessaoInvalida,
    message: 'Sessão encerrada.',
  );

  void _conferir(int? geracaoEsperada) {
    if (geracaoEsperada != null && geracaoEsperada != _geracao) {
      throw _encerrada();
    }
  }

  /// Grava (ou sobrescreve) o PDF da solicitação e devolve o arquivo.
  ///
  /// Com [geracaoEsperada], lança [AppException] `sessaoInvalida` e não deixa
  /// arquivo se um [limpar] aconteceu desde então (antes, durante ou depois da
  /// gravação).
  Future<File> salvar(
    int solicitacaoId,
    Uint8List bytes, {
    int? geracaoEsperada,
  }) async {
    _conferir(geracaoEsperada);
    final dir = await _diretorio();
    await dir.create(recursive: true);
    _conferir(geracaoEsperada);

    final destino = File(p.join(dir.path, 'solicitacao_$solicitacaoId.pdf'));
    // Grava num arquivo auxiliar e renomeia: nunca fica um PDF pela metade.
    final parcial = File('${destino.path}.parcial');
    try {
      await parcial.writeAsBytes(bytes, flush: true);
      _conferir(geracaoEsperada);
      await parcial.rename(destino.path);
      _conferir(geracaoEsperada);
    } on Object {
      await _apagarSilencioso(parcial);
      if (geracaoEsperada != null && geracaoEsperada != _geracao) {
        await _apagarSilencioso(destino);
        throw _encerrada();
      }
      rethrow;
    }
    return destino;
  }

  /// Apaga o diretório inteiro. Idempotente; tolera diretório inexistente e
  /// chamadas simultâneas.
  Future<void> limpar() async {
    _geracao++;
    final dir = await _diretorio();
    for (var tentativa = 1; ; tentativa++) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        // Outra chamada pode ter apagado antes: sumiu, está feito.
        if (!await dir.exists()) return;
        if (tentativa >= 3) rethrow;
      }
    }
  }

  Future<void> _apagarSilencioso(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // Já foi removido junto com o diretório.
    }
  }
}
