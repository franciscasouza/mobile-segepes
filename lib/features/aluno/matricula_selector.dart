import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/aluno_turma.dart';
import 'boletim/boletim_providers.dart';

/// Botão do `AppBar` que troca a matrícula (turma) usada pelas telas do
/// aluno. Só aparece quando o aluno tem mais de uma; com 0 ou 1 (ou enquanto
/// as matrículas carregam/falham) não desenha nada.
///
/// A escolha fica em [alunoTurmaSelecionadaProvider], que as telas do aluno
/// observam: trocar refaz a busca.
class MatriculaSelector extends ConsumerWidget {
  const MatriculaSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turmas = ref.watch(turmasProvider).value?.data;
    if (turmas == null || turmas.length < 2) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Trocar matrícula',
      icon: const Icon(Icons.swap_horiz),
      onPressed: () => abrirMatriculas(context),
    );
  }
}

/// Abre a folha com as matrículas do aluno para escolher a usada nas abas.
void abrirMatriculas(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const _FolhaDeMatriculas(),
);

class _FolhaDeMatriculas extends ConsumerWidget {
  const _FolhaDeMatriculas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turmas = ref.watch(turmasProvider).value?.data ?? const [];
    // A escolhida; sem escolha, a que o servidor usou no boletim.
    final emUso =
        ref.watch(alunoTurmaSelecionadaProvider) ??
        ref.watch(boletimProvider).value?.data.alunoTurmaId;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Matrículas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final t in turmas)
            _ItemDeMatricula(
              turma: t,
              emUso: t.alunoTurmaId == emUso,
              aoEscolher: () {
                ref.read(alunoTurmaSelecionadaProvider.notifier).state =
                    t.alunoTurmaId;
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }
}

class _ItemDeMatricula extends StatelessWidget {
  const _ItemDeMatricula({
    required this.turma,
    required this.emUso,
    required this.aoEscolher,
  });

  final TurmaAluno turma;
  final bool emUso;
  final VoidCallback aoEscolher;

  @override
  Widget build(BuildContext context) {
    // Textos do servidor, como vieram; só junta os que não estão vazios.
    final detalhes = [
      turma.periodoLetivo,
      turma.curso,
      turma.situacao,
    ].where((t) => t.trim().isNotEmpty).join(' · ');
    return ListTile(
      key: ValueKey('matricula-${turma.alunoTurmaId}'),
      selected: emUso,
      leading: emUso ? const Icon(Icons.check) : const SizedBox(width: 24),
      title: Text(turma.nomeTurma),
      subtitle: detalhes.isEmpty ? null : Text(detalhes),
      trailing: turma.ativa ? const Chip(label: Text('Ativa')) : null,
      onTap: aoEscolher,
    );
  }
}
