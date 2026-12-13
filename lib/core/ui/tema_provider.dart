import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_providers.dart';

const _chave = 'preferencia_tema';

/// Tema escolhido pela pessoa: o do sistema (padrão), claro ou escuro.
/// Fica guardado no aparelho e não é dado pessoal: sobrevive ao "Sair".
final temaProvider = NotifierProvider<TemaController, ThemeMode>(
  TemaController.new,
);

class TemaController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _carregar();
    return ThemeMode.system;
  }

  Future<void> _carregar() async {
    try {
      final salvo = await ref.read(secureStoreProvider).read(_chave);
      final modo = _deTexto(salvo);
      if (modo != null) state = modo;
    } on Object {
      // Sem acesso ao armazenamento: fica o tema do sistema.
    }
  }

  Future<void> definir(ThemeMode modo) async {
    state = modo;
    try {
      await ref.read(secureStoreProvider).write(_chave, modo.name);
    } on Object {
      // Não salvar não impede a troca agora.
    }
  }

  /// Alterna entre claro e escuro a partir do que está na tela.
  Future<void> alternar(Brightness atual) =>
      definir(atual == Brightness.dark ? ThemeMode.light : ThemeMode.dark);

  static ThemeMode? _deTexto(String? texto) => switch (texto) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    'system' => ThemeMode.system,
    _ => null,
  };
}

/// Botão de ícone que alterna entre claro e escuro (sol/lua).
class BotaoTema extends ConsumerWidget {
  const BotaoTema({super.key, this.cor});

  final Color? cor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      key: const ValueKey('botao-tema'),
      tooltip: escuro ? 'Usar tema claro' : 'Usar tema escuro',
      color: cor,
      icon: Icon(escuro ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: () => ref
          .read(temaProvider.notifier)
          .alternar(Theme.of(context).brightness),
    );
  }
}

/// Seletor completo (Sistema, Claro, Escuro), para a tela de Conta.
class SeletorTema extends ConsumerWidget {
  const SeletorTema({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modo = ref.watch(temaProvider);
    return SegmentedButton<ThemeMode>(
      key: const ValueKey('seletor-tema'),
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(
          value: ThemeMode.system,
          icon: Icon(Icons.brightness_auto_outlined),
          label: Text('Sistema'),
        ),
        ButtonSegment(
          value: ThemeMode.light,
          icon: Icon(Icons.light_mode_outlined),
          label: Text('Claro'),
        ),
        ButtonSegment(
          value: ThemeMode.dark,
          icon: Icon(Icons.dark_mode_outlined),
          label: Text('Escuro'),
        ),
      ],
      selected: {modo},
      onSelectionChanged: (s) =>
          ref.read(temaProvider.notifier).definir(s.first),
    );
  }
}
