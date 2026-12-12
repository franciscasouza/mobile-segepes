import 'package:material_ui/material_ui.dart';

import '../errors/app_exception.dart';

const mensagemManutencaoPadrao =
    'Sistema em manutenção. Tente novamente mais tarde.';

String _doServidor(AppException e, String padrao) =>
    e.message.trim().isEmpty ? padrao : e.message;

/// Texto exibível para [e]. Chame só depois de checar
/// [AppExceptionUi.erroSilencioso]: `cancelado`, `sessaoInvalida` e
/// `senhaTrocaObrigatoria` não devem virar mensagem na tela. Usa a `message` do servidor só onde o guia manda
/// (requisição inválida, perfil indisponível, manutenção); no resto, texto
/// genérico em pt-BR.
String mensagemDeErro(AppException e) => switch (e.code) {
  AppErrorCode.requisicaoInvalida => _doServidor(
    e,
    'Não foi possível processar a solicitação.',
  ),
  AppErrorCode.perfilNaoDisponivel => _doServidor(
    e,
    'Este perfil não está disponível no aplicativo.',
  ),
  AppErrorCode.manutencao => _doServidor(e, mensagemManutencaoPadrao),
  AppErrorCode.muitasRequisicoes =>
    'Muitas requisições em pouco tempo. Aguarde um instante e tente de novo.',
  AppErrorCode.offline =>
    'Sem conexão com a internet. Verifique sua rede e tente novamente.',
  AppErrorCode.naoEncontrado => 'Este item não existe mais.',
  AppErrorCode.semPermissao =>
    'Você não tem permissão para acessar este conteúdo.',
  AppErrorCode.naoAutenticado => 'Você precisa entrar novamente.',
  AppErrorCode.credenciaisInvalidas => 'CPF ou senha inválidos.',
  AppErrorCode.senhaTrocaObrigatoria =>
    'É necessário trocar a senha para continuar.',
  AppErrorCode.erroInterno => 'Algo deu errado do nosso lado. Tente novamente.',
  AppErrorCode.sessaoInvalida => 'Sua sessão expirou. Entre novamente.',
  AppErrorCode.cancelado => 'Operação cancelada.',
  AppErrorCode.desconhecido =>
    'Não foi possível concluir a operação. Tente novamente.',
};

extension AppExceptionUi on AppException {
  /// `true` quando a tela NÃO deve mostrar erro: `cancelado` (contexto mudou
  /// no meio da operação), `sessaoInvalida` (quem cuida é o `AuthState` e o
  /// roteador, que levam ao login) e `senhaTrocaObrigatoria` (o interceptor
  /// leva o `AuthState` a `PrecisaTrocarSenha` e o roteador abre a troca de
  /// senha, que já explica o motivo). Telas que tratam a exceção por conta
  /// própria (snackbar, diálogo) devem checar isto antes de exibir
  /// [mensagemDeErro].
  bool get erroSilencioso =>
      code == AppErrorCode.cancelado ||
      code == AppErrorCode.sessaoInvalida ||
      code == AppErrorCode.senhaTrocaObrigatoria;

  /// Repetir a mesma chamada pode dar certo: só falhas transitórias. Nunca
  /// para erro de requisição (`400`), permissão, perfil, `404`, credenciais,
  /// nem para os silenciosos.
  bool get repetivel => switch (code) {
    AppErrorCode.offline ||
    AppErrorCode.erroInterno ||
    AppErrorCode.manutencao ||
    AppErrorCode.muitasRequisicoes ||
    AppErrorCode.desconhecido => true,
    _ => false,
  };
}

/// Erro de carregamento da tela. Não desenha nada para erros silenciosos
/// (ver [AppExceptionUi.erroSilencioso]). O botão "Tentar novamente" só
/// aparece se [aoTentarDeNovo] foi dado e o erro é transitório
/// ([AppExceptionUi.repetivel]).
class ErrorView extends StatelessWidget {
  const ErrorView(this.erro, {super.key, this.aoTentarDeNovo});

  final AppException erro;
  final VoidCallback? aoTentarDeNovo;

  @override
  Widget build(BuildContext context) {
    if (erro.erroSilencioso) return const SizedBox.shrink();
    final tema = Theme.of(context);
    final podeRepetir = aoTentarDeNovo != null && erro.repetivel;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: tema.colorScheme.error),
            const SizedBox(height: 12),
            Text(
              mensagemDeErro(erro),
              textAlign: TextAlign.center,
              style: tema.textTheme.bodyLarge,
            ),
            if (podeRepetir) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: aoTentarDeNovo,
                child: const Text('Tentar novamente'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
