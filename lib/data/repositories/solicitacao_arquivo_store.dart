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

  AppException _cancelada() => const AppException(
    code: AppErrorCode.cancelado,
    message: 'Operação cancelada.',
  );

  void _conferir(int geracaoEsperada) {
    if (geracaoEsperada != _geracao) throw _cancelada();
  }

  /// Grava (ou sobrescreve) o PDF da solicitação e devolve o arquivo.
  ///
  /// Lança [AppException] `cancelado` e não deixa arquivo se um [limpar]
  /// aconteceu desde que [geracaoEsperada] foi lida (antes, durante ou depois
  /// da gravação).
  Future<File> salvar(
    int solicitacaoId,
    Uint8List bytes, {
    required int geracaoEsperada,
  }) async {
    _conferir(geracaoEsperada);
    final dir = await _diretorio();
    final destino = File(p.join(dir.path, 'solicitacao_$solicitacaoId.pdf'));
    // Grava num arquivo auxiliar e renomeia: nunca fica um PDF pela metade.
    final parcial = File('${destino.path}.parcial');
    try {
      await dir.create(recursive: true);
      _conferir(geracaoEsperada);
      await parcial.writeAsBytes(bytes, flush: true);
      _conferir(geracaoEsperada);
      await parcial.rename(destino.path);
      _conferir(geracaoEsperada);
    } on Object {
      await _apagarSilencioso(parcial);
      if (geracaoEsperada != _geracao) {
        await _apagarSilencioso(destino);
        await _apagarDiretorioVazio(dir);
        throw _cancelada();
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

  /// Um [limpar] que cai durante o `create` deixaria o diretório vazio de volta.
  Future<void> _apagarDiretorioVazio(Directory dir) async {
    try {
      await dir.delete(); // sem recursive: só se estiver vazio
    } on FileSystemException {
      // Não existe ou tem conteúdo (de uma gravação mais nova): deixa.
    }
  }
}
