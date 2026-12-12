import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/ui/error_view.dart';
import '../../core/ui/loading_view.dart';
import '../../core/ui/offline_badge.dart';
import '../../data/cache/cached_fetch.dart';

/// Casca comum das telas de leitura do aluno (boletim, frequência, horário,
/// conteúdos...): carregando, erro e dado, com o aviso de dado antigo.
///
/// - carregando: [LoadingView];
/// - erro: [ErrorView] (silencioso para `cancelado`/`sessaoInvalida`; o
///   botão "Tentar novamente" só aparece em falha transitória);
/// - dado: [OfflineBadge] com o `fetchedAt` ORIGINAL quando veio do cache
///   ([avisoDeDadoAntigo] liga/desliga) e, abaixo, o que [construir] devolve.
class LoadedAsyncView<T> extends StatelessWidget {
  const LoadedAsyncView({
    super.key,
    required this.valor,
    required this.aoTentarDeNovo,
    required this.construir,
    this.avisoDeDadoAntigo = true,
  });

  final AsyncValue<Loaded<T>> valor;
  final VoidCallback aoTentarDeNovo;

  /// Recebe o dado e o [Loaded] (para quem precisa de `antigo`/`fetchedAt`).
  final Widget Function(T dado, Loaded<T> carregado) construir;
  final bool avisoDeDadoAntigo;

  @override
  Widget build(BuildContext context) => valor.when(
    loading: () => const LoadingView(),
    error: (erro, _) => ErrorView(
      // O repositório só lança AppException; qualquer outra coisa é erro
      // genérico (sem expor o texto original).
      erro is AppException
          ? erro
          : const AppException(code: AppErrorCode.desconhecido, message: ''),
      aoTentarDeNovo: aoTentarDeNovo,
    ),
    data: (carregado) {
      final corpo = construir(carregado.data, carregado);
      if (!avisoDeDadoAntigo || !carregado.antigo) return corpo;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OfflineBadge(carregado.fetchedAt),
          Expanded(child: corpo),
        ],
      );
    },
  );
}
