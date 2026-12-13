import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Marca de "esta instalação já rodou": detecta uma instalação nova.
///
/// No iOS os itens do Keychain sobrevivem à desinstalação; sem esta marca,
/// reinstalar o app restauraria a sessão (e o id da instalação) do usuário
/// anterior. A marca fica num diretório que o sistema apaga junto com o app.
abstract class MarcaDeInstalacao {
  Future<bool> existe();
  Future<void> marcar();
}

/// Marca em arquivo no diretório de suporte do app
/// (`getApplicationSupportDirectory`), removido na desinstalação no Android e
/// no iOS. Verificada em aparelho (checklist do guia, item 14).
class ArquivoMarcaDeInstalacao implements MarcaDeInstalacao {
  ArquivoMarcaDeInstalacao({Future<Directory> Function()? diretorio})
    : _diretorio = diretorio ?? getApplicationSupportDirectory;

  static const _nomeArquivo = 'instalacao.marca';

  final Future<Directory> Function() _diretorio;

  Future<File> _arquivo() async =>
      File(p.join((await _diretorio()).path, _nomeArquivo));

  @override
  Future<bool> existe() async => (await _arquivo()).exists();

  @override
  Future<void> marcar() async {
    final arquivo = await _arquivo();
    await arquivo.create(recursive: true);
  }
}
