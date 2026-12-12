import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';

import '../../../app_providers.dart';
import '../../../data/models/solicitacao.dart';
import '../boletim/boletim_providers.dart';

// Sem repetição automática: quem decide repetir é o usuário, e só em erro
// transitório. Nunca repete uma escrita sozinha.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Caminho da lista de solicitações (aba) e das telas empilhadas.
const rotaSolicitacoes = '/aluno/solicitacoes';
const rotaNovaSolicitacao = '/aluno/solicitacoes/nova';
String rotaDaSolicitacao(int id) => '/aluno/solicitacoes/$id';

/// Solicitações do aluno, como o servidor devolve (mais recente primeiro).
/// SEM cache: offline vira erro com "Tentar novamente", nunca lista antiga.
final solicitacoesProvider =
    FutureProvider.autoDispose<List<SolicitacaoResumo>>((ref) {
      ref.watch(identidadeSessaoProvider);
      return ref.watch(alunoRepositoryProvider).solicitacoes();
    }, retry: _semRepeticao);

/// Tipos de documento do catálogo da instituição.
final tiposDocumentoProvider = FutureProvider.autoDispose<List<TipoDocumento>>((
  ref,
) {
  ref.watch(identidadeSessaoProvider);
  return ref.watch(alunoRepositoryProvider).tiposDocumento();
}, retry: _semRepeticao);

/// Detalhe de uma solicitação (sem cache).
final solicitacaoDetalheProvider = FutureProvider.autoDispose
    .family<SolicitacaoDetalhe, int>((ref, id) {
      ref.watch(identidadeSessaoProvider);
      return ref.watch(alunoRepositoryProvider).solicitacao(id);
    }, retry: _semRepeticao);

/// O aparelho não conseguiu abrir o documento (sem leitor de PDF, por
/// exemplo). A mensagem é fixa: nada de caminho de arquivo.
class ArquivoNaoAbertoException implements Exception {
  const ArquivoNaoAbertoException();

  static const mensagem = 'Não foi possível abrir o documento neste aparelho.';

  @override
  String toString() => 'ArquivoNaoAbertoException()';
}

/// Abre um arquivo baixado no aplicativo do sistema. Atrás de uma interface
/// para os testes nunca chamarem o plugin.
abstract class AbridorDeArquivo {
  /// Lança [ArquivoNaoAbertoException] se o aparelho não abriu o arquivo.
  Future<void> abrir(File f);
}

/// Implementação real, com `open_filex`.
class AbridorOpenFilex implements AbridorDeArquivo {
  const AbridorOpenFilex();

  @override
  Future<void> abrir(File f) async {
    final ResultType tipo;
    try {
      tipo = (await OpenFilex.open(f.path)).type;
    } on Object {
      throw const ArquivoNaoAbertoException();
    }
    if (tipo != ResultType.done) throw const ArquivoNaoAbertoException();
  }
}

final abridorDeArquivoProvider = Provider<AbridorDeArquivo>(
  (ref) => const AbridorOpenFilex(),
);
