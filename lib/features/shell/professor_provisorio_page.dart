import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/ui/error_view.dart';
import '../../data/models/sessao.dart';
import '../auth/auth_controller.dart';

/// Tela provisória do perfil Professor (a área real é da fase 3).
class ProfessorProvisorioPage extends ConsumerWidget {
  const ProfessorProvisorioPage({super.key});

  List<ContextoApp> _outros(AuthState estado) {
    if (estado is! Autenticado) return const [];
    final s = estado.sessao;
    return [
      for (final c in s.contextosDisponiveis)
        if (c != s.contextoAtual && c.perfil != PerfilApp.desconhecido) c,
    ];
  }

  Future<void> _trocar(BuildContext context, WidgetRef ref) async {
    final outros = _outros(ref.read(authControllerProvider));
    final messenger = ScaffoldMessenger.of(context);
    final escolhido = await showDialog<ContextoApp>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Trocar contexto'),
        children: [
          for (final c in outros)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(c),
              child: Text('${c.nomeInstituicao} — ${c.perfil.rotulo}'),
            ),
        ],
      ),
    );
    if (escolhido == null) return;
    try {
      await ref.read(authControllerProvider.notifier).trocarContexto(escolhido);
    } on AppException catch (e) {
      // Se a sessão terminou (caminho fechado do controlador), o AuthState já
      // carrega a mensagem para o login e o roteador está navegando: um
      // snackbar aqui seria uma segunda mensagem, contraditória. Só avisa
      // quando o usuário continua autenticado (por exemplo, perfil
      // indisponível). A mesma regra vale para a tela de login (Task 10):
      // mensagem que já está em `NaoAutenticado.mensagem` não vira snackbar.
      if (e.erroSilencioso || !context.mounted) return;
      if (ref.read(authControllerProvider) is! Autenticado) return;
      messenger.showSnackBar(SnackBar(content: Text(mensagemDeErro(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final temOutro = _outros(ref.watch(authControllerProvider)).isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Professor')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'A área do professor chega em uma próxima versão.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (temOutro) ...[
                OutlinedButton(
                  onPressed: () => _trocar(context, ref),
                  child: const Text('Trocar contexto'),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: () =>
                    ref.read(authControllerProvider.notifier).sair(),
                child: const Text('Sair'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
