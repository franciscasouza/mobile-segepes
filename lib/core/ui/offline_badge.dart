import 'package:material_ui/material_ui.dart';

import '../format/formatters.dart';

/// Aviso de dado antigo (servido do cache por falta de conexão ou falha do
/// servidor). [fetchedAt] é exibido no fuso do aparelho.
class OfflineBadge extends StatelessWidget {
  const OfflineBadge(this.fetchedAt, {super.key});

  final DateTime fetchedAt;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: cores.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: cores.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Atualizado em ${formatarDataHora(fetchedAt)} — sem conexão',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cores.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}
