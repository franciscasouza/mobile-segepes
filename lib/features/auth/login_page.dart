import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/format/cpf_input_formatter.dart';
import '../../core/ui/error_view.dart';
import '../../core/ui/logo_segepes.dart';
import '../../core/ui/tema_provider.dart';
import 'auth_controller.dart';

const _mensagemOffline = 'Sem conexão. Verifique sua internet.';

/// Tela de entrada (CPF + senha). Rota própria, com `Scaffold` próprio.
///
/// Uma mensagem só por vez, no aviso acima do formulário: o erro desta
/// tentativa, ou, na falta dele, o `NaoAutenticado.mensagem` do estado (que
/// também carrega `credenciaisInvalidas`/`perfilNaoDisponivel`, então esses
/// dois nunca aparecem duplicados).
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _cpf = TextEditingController();
  final _senha = TextEditingController();
  bool _enviando = false;
  bool _senhaVisivel = false;
  String? _erro;

  @override
  void dispose() {
    _cpf.dispose();
    _senha.dispose();
    super.dispose();
  }

  String _textoDoErro(AppException e) => switch (e.code) {
    AppErrorCode.credenciaisInvalidas =>
      e.message.trim().isEmpty ? mensagemDeErro(e) : e.message,
    AppErrorCode.offline => _mensagemOffline,
    _ => mensagemDeErro(e),
  };

  Future<void> _enviar() async {
    if (_enviando) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final cpf = CpfInputFormatter.soDigitos(_cpf.text);
    final senha = _senha.text;
    setState(() {
      _enviando = true;
      _erro = null;
    });
    final auth = ref.read(authControllerProvider.notifier);
    try {
      await auth.entrar(cpf: cpf, senha: senha);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        // Silencioso: nada a mostrar (o AuthState/roteador cuidam).
        _erro = e.erroSilencioso ? null : _textoDoErro(e);
        if (e.code == AppErrorCode.credenciaisInvalidas) _senha.clear();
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
    // Sucesso: o roteador troca de tela. Só libera o botão se a página
    // ainda existir.
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(authControllerProvider);
    final avisoDoEstado = estado is NaoAutenticado ? estado.mensagem : null;
    final aviso = _erro ?? avisoDoEstado;
    final tema = Theme.of(context);

    final formulario = Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bem-vindo de volta', style: tema.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Entre com seu CPF e senha para continuar',
            style: tema.textTheme.bodyMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          if (aviso != null && aviso.trim().isNotEmpty) ...[
            _Aviso(aviso),
            const SizedBox(height: 16),
          ],
          TextFormField(
            key: const ValueKey('campo-cpf'),
            controller: _cpf,
            enabled: !_enviando,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            inputFormatters: const [CpfInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'CPF',
              hintText: '000.000.000-00',
            ),
            validator: (v) => CpfInputFormatter.soDigitos(v ?? '').length == 11
                ? null
                : 'Informe o CPF completo.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('campo-senha'),
            controller: _senha,
            enabled: !_enviando,
            obscureText: !_senhaVisivel,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _enviar(),
            decoration: InputDecoration(
              labelText: 'Senha',
              suffixIcon: IconButton(
                tooltip: _senhaVisivel ? 'Ocultar senha' : 'Mostrar senha',
                color: tema.colorScheme.primary,
                icon: Icon(
                  _senhaVisivel ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () => setState(() => _senhaVisivel = !_senhaVisivel),
              ),
            ),
            validator: (v) =>
                (v == null || v.isEmpty) ? 'Informe a senha.' : null,
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('botao-entrar'),
            onPressed: _enviando ? null : _enviar,
            child: _enviando
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Entrar'),
          ),
        ],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: tema.colorScheme.surface,
        body: LayoutBuilder(
          builder: (context, c) {
            // Tela baixa (paisagem, teclado aberto): cabeçalho só com a marca.
            final compacto = c.maxHeight < 640;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Cabecalho(compacto: compacto),
                    Transform.translate(
                      offset: const Offset(0, -24),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tema.colorScheme.surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: formulario,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Faixa da marca no topo: o degradê e os círculos do site, o selo, o nome
/// e, com espaço, o lema.
class _Cabecalho extends StatelessWidget {
  const _Cabecalho({required this.compacto});

  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final topo = MediaQuery.paddingOf(context).top;
    const branco = Color(0xFFFFFFFF);
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: CoresMarca.degrade),
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, topo + 20, 24, 24 + 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                SeloSegepes(tamanho: 40),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'SEGEPES',
                    style: TextStyle(
                      color: branco,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                BotaoTema(cor: branco),
              ],
            ),
            if (!compacto) ...[
              const SizedBox(height: 40),
              const Text(
                'Toda a rotina acadêmica em um só lugar',
                style: TextStyle(
                  color: branco,
                  fontSize: 26,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Boletim, frequência, horário e documentos na palma da mão.',
                style: TextStyle(color: Color(0xEBFFFFFF), fontSize: 14),
              ),
            ],
          ],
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
        key: const ValueKey('aviso-login'),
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
