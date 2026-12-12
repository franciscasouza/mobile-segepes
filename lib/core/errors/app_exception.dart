/// Categorias de erro que o app sabe tratar (guia da API, seção 4).
enum AppErrorCode {
  naoAutenticado,
  sessaoInvalida,
  credenciaisInvalidas,
  semPermissao,
  perfilNaoDisponivel,
  senhaTrocaObrigatoria,
  requisicaoInvalida,
  naoEncontrado,
  muitasRequisicoes,
  manutencao,
  erroInterno,
  offline,
  desconhecido,

  /// Operação abandonada porque o contexto mudou no meio dela (logout,
  /// troca de contexto). Cancelamento silencioso: a tela não mostra erro.
  cancelado,
}

/// Erro de domínio já traduzido a partir da resposta HTTP (ou da falta dela).
///
/// [message] é texto exibível ao usuário (nunca vazio). [rawCode] é o `code`
/// bruto do servidor, quando houver. Não carrega corpo da resposta.
class AppException implements Exception {
  const AppException({
    required this.code,
    required this.message,
    this.statusCode,
    this.rawCode,
  });

  final AppErrorCode code;
  final int? statusCode;
  final String message;
  final String? rawCode;

  /// Dado antigo do cache só pode ser servido nestes casos: sem conexão,
  /// `5xx` e manutenção. Nunca em `4xx` (inclui `404`).
  bool get podeUsarCache =>
      code == AppErrorCode.offline ||
      code == AppErrorCode.erroInterno ||
      code == AppErrorCode.manutencao;

  /// Sem [message]: o texto pode conter dado do servidor.
  @override
  String toString() =>
      'AppException(${code.name}, status: $statusCode, code: $rawCode)';
}
