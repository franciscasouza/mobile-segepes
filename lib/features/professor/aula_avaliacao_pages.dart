import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../data/models/professor.dart';
import '../aluno/loaded_async_view.dart';
import 'componentes_professor.dart';
import 'professor_providers.dart';
import 'textos_professor.dart';

const _avisoSoLeitura =
    'Lançar pelo app chega na próxima versão (com envio offline).';

int _idDaRota(GoRouterState s, String nome) =>
    int.tryParse(s.pathParameters[nome] ?? '') ?? 0;

/// Chamada de uma aula, como está no pacote (só leitura nesta etapa).
class AulaPage extends ConsumerWidget {
  const AulaPage({super.key, required this.disciplinaId, required this.aulaId});

  factory AulaPage.daRota(GoRouterState s) => AulaPage(
    disciplinaId: _idDaRota(s, 'id'),
    aulaId: _idDaRota(s, 'aulaId'),
  );

  final int disciplinaId;
  final int aulaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chamada')),
      body: LoadedAsyncView(
        valor: ref.watch(pacoteProvider(disciplinaId)),
        aoTentarDeNovo: () => ref.invalidate(pacoteProvider(disciplinaId)),
        construir: (p, _) {
          final aula = p.aula(aulaId);
          if (aula == null) {
            return const _NaoEncontrada('Esta aula não está mais no pacote.');
          }
          return _Chamada(pacote: p, aula: aula);
        },
      ),
    );
  }
}

class _Chamada extends StatelessWidget {
  const _Chamada({required this.pacote, required this.aula});

  final PacoteDisciplina pacote;
  final Aula aula;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final elegiveis = aula.chamada.elegiveis.toSet();
    final conteudo = aula.conteudo?.trim() ?? '';
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      children: [
        Cartao(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      pacote.disciplina.nome,
                      style: tema.textTheme.titleSmall,
                    ),
                  ),
                  Etiqueta(
                    rotuloStatusAula(aula.status),
                    tom: aula.cancelada ? Tom.erro : Tom.neutro,
                  ),
                ],
              ),
              Text(
                [
                  pacote.disciplina.turma.nome,
                  formatarData(aula.data),
                  aula.quantidadeAulas == 1
                      ? '1 aula'
                      : '${aula.quantidadeAulas} aulas',
                  if (aula.origem != 'Regular') rotuloOrigemAula(aula.origem),
                ].join(' · '),
                style: sub,
              ),
              const SizedBox(height: 10),
              Text(
                aula.cancelada ? 'Motivo do cancelamento' : 'Conteúdo da aula',
                style: tema.textTheme.labelMedium?.copyWith(
                  color: tema.colorScheme.outline,
                ),
              ),
              Text(
                conteudo.isEmpty ? 'Não registrado' : conteudo,
                style: conteudo.isEmpty
                    ? tema.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: tema.colorScheme.outline,
                      )
                    : tema.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        AtualizadoEm(pacote.geradoEm),
        if (!aula.chamada.podeLancar)
          Aviso(
            icone: Icons.lock_outline,
            tom: Tom.erro,
            titulo: 'Chamada bloqueada',
            texto: textoDoMotivo(aula.chamada.motivoBloqueio),
          )
        else
          const Aviso(
            icone: Icons.info_outline,
            tom: Tom.info,
            titulo: _avisoSoLeitura,
          ),
        const TituloSecao('Alunos'),
        Cartao(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              for (final a in pacote.alunos)
                _LinhaChamada(
                  key: ValueKey('chamada-${a.alunoDisciplinaId}'),
                  aluno: a,
                  elegivel: elegiveis.contains(a.alunoDisciplinaId),
                  slots: aula.chamada.slotsDe(
                    a.alunoDisciplinaId,
                    aula.quantidadeAulas,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LinhaChamada extends StatelessWidget {
  const _LinhaChamada({
    super.key,
    required this.aluno,
    required this.elegivel,
    required this.slots,
  });

  final AlunoDiario aluno;
  final bool elegivel;
  final List<Slot> slots;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Opacity(
      opacity: elegivel ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AvatarAluno(aluno.nome, apagado: !elegivel),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aluno.nome, style: tema.textTheme.titleSmall),
                  if (!elegivel)
                    Text(
                      'Não elegível nesta data',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    ),
                ],
              ),
            ),
            if (elegivel)
              Wrap(
                spacing: 4,
                children: [for (final s in slots) PilulaSlot(s)],
              ),
          ],
        ),
      ),
    );
  }
}

/// Notas de uma avaliação, como estão no pacote (só leitura nesta etapa).
class AvaliacaoPage extends ConsumerWidget {
  const AvaliacaoPage({
    super.key,
    required this.disciplinaId,
    required this.avaliacaoId,
  });

  factory AvaliacaoPage.daRota(GoRouterState s) => AvaliacaoPage(
    disciplinaId: _idDaRota(s, 'id'),
    avaliacaoId: _idDaRota(s, 'avaliacaoId'),
  );

  final int disciplinaId;
  final int avaliacaoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notas')),
      body: LoadedAsyncView(
        valor: ref.watch(pacoteProvider(disciplinaId)),
        aoTentarDeNovo: () => ref.invalidate(pacoteProvider(disciplinaId)),
        construir: (p, _) {
          final a = p.avaliacao(avaliacaoId);
          if (a == null) {
            return const _NaoEncontrada(
              'Esta avaliação não está mais no pacote.',
            );
          }
          return _Notas(pacote: p, avaliacao: a);
        },
      ),
    );
  }
}

class _Notas extends StatelessWidget {
  const _Notas({required this.pacote, required this.avaliacao});

  final PacoteDisciplina pacote;
  final Avaliacao avaliacao;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final a = avaliacao;
    final elegiveis = a.elegiveis.toSet();
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    String? etapa;
    for (final e in pacote.etapas) {
      if (e.id == a.etapaId) etapa = e.nome;
    }
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      children: [
        Cartao(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.titulo, style: tema.textTheme.titleMedium),
              Text(
                [
                  pacote.disciplina.nome,
                  ?etapa,
                  if (a.data != null) formatarData(a.data!),
                ].join(' · '),
                style: sub,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (a.tipo.isNotEmpty) Etiqueta(a.tipo),
                  Etiqueta(
                    'Nota de 0 a ${formatarNumero(a.valor)}',
                    tom: Tom.info,
                  ),
                  if (a.recuperacao)
                    const Etiqueta('Recuperação', tom: Tom.aviso),
                ],
              ),
              if ((a.descricao ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(a.descricao!, style: tema.textTheme.bodyMedium),
              ],
            ],
          ),
        ),
        AtualizadoEm(pacote.geradoEm),
        if (!a.podeLancar)
          Aviso(
            icone: Icons.lock_outline,
            tom: Tom.erro,
            titulo: 'Lançamento bloqueado',
            texto: textoDoMotivo(a.motivoBloqueio),
          )
        else
          const Aviso(
            icone: Icons.info_outline,
            tom: Tom.info,
            titulo: _avisoSoLeitura,
          ),
        const TituloSecao('Alunos'),
        Cartao(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              for (final al in pacote.alunos)
                _LinhaNota(
                  key: ValueKey('nota-${al.alunoDisciplinaId}'),
                  aluno: al,
                  elegivel: elegiveis.contains(al.alunoDisciplinaId),
                  nota: a.notaDe(al.alunoDisciplinaId),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LinhaNota extends StatelessWidget {
  const _LinhaNota({
    super.key,
    required this.aluno,
    required this.elegivel,
    required this.nota,
  });

  final AlunoDiario aluno;
  final bool elegivel;
  final NotaLancada? nota;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final obs = nota?.observacao?.trim() ?? '';
    return Opacity(
      opacity: elegivel ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AvatarAluno(aluno.nome, apagado: !elegivel),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aluno.nome, style: tema.textTheme.titleSmall),
                  if (!elegivel)
                    Text(
                      'Não elegível',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    )
                  else if (obs.isNotEmpty)
                    Text(
                      obs,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    ),
                ],
              ),
            ),
            // Sem lançamento = "—", nunca 0.
            Text(
              nota?.nota == null ? '—' : '${nota!.nota}',
              style: tema.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: nota?.nota == null ? tema.colorScheme.outline : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NaoEncontrada extends StatelessWidget {
  const _NaoEncontrada(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(texto, textAlign: TextAlign.center),
    ),
  );
}
