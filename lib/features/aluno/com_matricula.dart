import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/offline_badge.dart';
import 'boletim/boletim_providers.dart';
import 'loaded_async_view.dart';

/// Casca das abas do aluno que dependem de uma matrícula (boletim,
/// frequência, horário): carrega as matrículas e, com pelo menos uma,
/// devolve [construir]. Sem nenhuma, mostra "Você ainda não possui
/// matrícula." em vez de pedir o dado (o servidor responderia `404`).
///
/// [aoTentarDeNovo] roda no botão "Tentar novamente" do erro ao listar as
/// matrículas; quem chama invalida ali as matrículas e o seu próprio dado.
class ComMatricula extends ConsumerWidget {
  const ComMatricula({
    super.key,
    required this.aoTentarDeNovo,
    required this.construir,
  });

  final VoidCallback aoTentarDeNovo;
  final WidgetBuilder construir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LoadedAsyncView(
      valor: ref.watch(turmasProvider),
      aoTentarDeNovo: aoTentarDeNovo,
      // O aviso de dado antigo é o da própria tela (abaixo), para não
      // aparecer duas vezes; só o caso "sem matrícula" mostra o das
      // matrículas.
      avisoDeDadoAntigo: false,
      construir: (turmas, carregadas) {
        if (turmas.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (carregadas.antigo) OfflineBadge(carregadas.fetchedAt),
              const Expanded(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Você ainda não possui matrícula.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return construir(context);
      },
    );
  }
}
