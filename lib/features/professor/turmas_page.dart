import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/componentes.dart';
import '../../data/models/professor.dart';
import '../aluno/loaded_async_view.dart';
import 'componentes_professor.dart';
import 'professor_providers.dart';

/// Aba "Turmas": as disciplinas do professor (§3.1), com o bloqueio de cada
/// uma. Não há "período atual": mostra tudo o que o servidor listou.
class TurmasPage extends ConsumerWidget {
  const TurmasPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LoadedAsyncView(
      valor: ref.watch(disciplinasProfessorProvider),
      aoTentarDeNovo: () => ref.invalidate(disciplinasProfessorProvider),
      construir: (lista, _) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(disciplinasProfessorProvider);
          try {
            await ref.read(disciplinasProfessorProvider.future);
          } on Object {
            // O erro aparece na própria tela.
          }
        },
        child: _Lista(lista),
      ),
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista(this.lista);

  final DisciplinasProfessor lista;

  @override
  Widget build(BuildContext context) {
    if (lista.disciplinas.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Nenhuma disciplina atribuída a você.')),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        AtualizadoEm(lista.geradoEm),
        for (final d in lista.disciplinas)
          _CartaoDisciplina(key: ValueKey('disciplina-${d.id}'), d),
      ],
    );
  }
}

class _CartaoDisciplina extends StatelessWidget {
  const _CartaoDisciplina(this.d, {super.key});

  final DisciplinaProfessor d;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    final linha2 = [
      d.turma.nome,
      if ((d.curso ?? '').trim().isNotEmpty) d.curso!,
    ].join(' · ');
    final alunos = d.totalAlunos == null
        ? null
        : (d.totalAlunos == 1 ? '1 aluno' : '${d.totalAlunos} alunos');
    return Cartao(
      aoTocar: () => context.push(caminhoDisciplina(d.id)),
      child: Row(
        children: [
          IconeQuadrado(
            d.bloqueio == null ? Icons.menu_book_outlined : Icons.lock_outline,
            tom: d.bloqueio == null ? Tom.info : Tom.erro,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.nome, style: tema.textTheme.titleSmall),
                Text(linha2, style: sub),
                Text(
                  [
                    if (d.modulo.nome.isNotEmpty) d.modulo.nome,
                    if (d.periodo.nome.isNotEmpty) d.periodo.nome,
                    ?alunos,
                  ].join(' · '),
                  style: sub,
                ),
                if (d.bloqueio != null) ...[
                  const SizedBox(height: 6),
                  Etiqueta(
                    d.bloqueio!.mensagem.trim().isEmpty
                        ? 'Bloqueada'
                        : d.bloqueio!.mensagem,
                    tom: Tom.erro,
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: tema.colorScheme.outline),
        ],
      ),
    );
  }
}
