import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/ui/error_view.dart';
import 'auth_controller.dart';

/// Troca de senha OBRIGATÓRIA (primeiro acesso ou senha expirada): o roteador
/// manda `PrecisaTrocarSenha` para cá. Não é uma tela de troca voluntária.
/// Em sucesso não navega: o `AuthState` muda e o roteador redireciona.
class TrocarSenhaPage extends ConsumerStatefulWidget {
  const TrocarSenhaPage({super.key});

  @override
  ConsumerState<TrocarSenhaPage> createState() => _TrocarSenhaPageState();
}

class _TrocarSenhaPageState extends ConsumerState<TrocarSenhaPage> {
  final _formKey = GlobalKey<FormState>();
  final _atual = TextEditingController();
  final _nova = TextEditingController();
  final _confirmar = TextEditingController();
  bool _enviando = false;
  bool _saindo = false;
  bool _visivel = false;
  String? _erro;

  @override
  void dispose() {
    _atual.dispose();
    _nova.dispose();
    _confirmar.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_enviando || _saindo) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _enviando = true;
      _erro = null;
    });
    final auth = ref.read(authControllerProvider.notifier);
    try {
      await auth.trocarSenha(
        senhaAtual: _atual.text,
        novaSenha: _nova.text,
        confirmar: _confirmar.text,
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erro = e.erroSilencioso ? null : mensagemDeErro(e);
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erro = mensagemDeErro(
          const AppException(code: AppErrorCode.desconhecido, message: ''),
        );
      });
      return;
    }
    if (mounted) setState(() => _enviando = false);
  }

  Future<void> _sair() async {
    if (_saindo) return;
    setState(() => _saindo = true);
    final auth = ref.read(authControllerProvider.notifier);
    try {
      await auth.sair();
    } catch (_) {
      // A limpeza local do controlador não lança; nada a mostrar.
    }
    if (mounted) setState(() => _saindo = false);
  }

  InputDecoration _decoracao(String rotulo) => InputDecoration(
    labelText: rotulo,
    border: const OutlineInputBorder(),
    suffixIcon: IconButton(
      tooltip: _visivel ? 'Ocultar senhas' : 'Mostrar senhas',
      icon: Icon(_visivel ? Icons.visibility_off : Icons.visibility),
      onPressed: () => setState(() => _visivel = !_visivel),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final ocupado = _enviando || _saindo;
    return Scaffold(
      appBar: AppBar(title: const Text('Trocar senha')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Para continuar, você precisa definir uma nova senha.',
                      style: tema.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 16),
                    if (_erro != null) ...[
                      _Aviso(_erro!),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      key: const ValueKey('campo-senha-atual'),
                      controller: _atual,
                      enabled: !ocupado,
                      obscureText: !_visivel,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textInputAction: TextInputAction.next,
                      decoration: _decoracao('Senha atual'),
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Informe a senha atual.'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey('campo-nova-senha'),
                      controller: _nova,
                      enabled: !ocupado,
                      obscureText: !_visivel,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textInputAction: TextInputAction.next,
                      decoration: _decoracao('Nova senha'),
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Informe a nova senha.'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey('campo-confirmar-senha'),
                      controller: _confirmar,
                      enabled: !ocupado,
                      obscureText: !_visivel,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _enviar(),
                      decoration: _decoracao('Confirmar nova senha'),
                      validator: (v) {
                        if (v == null || v.isEmpty) {
                          return 'Confirme a nova senha.';
                        }
                        return v == _nova.text
                            ? null
                            : 'As senhas não conferem.';
                      },
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const ValueKey('botao-trocar-senha'),
                      onPressed: ocupado ? null : _enviar,
                      child: _enviando
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Trocar senha'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _saindo ? null : _sair,
                      child: const Text('Sair'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cores.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: cores.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                texto,
                style: TextStyle(color: cores.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
