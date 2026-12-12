import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../core/ui/offline_badge.dart';
import '../../../data/models/aluno_boletim.dart';
import '../loaded_async_view.dart';
import 'boletim_providers.dart';

const _semValor = '—';

/// Boletim da matrícula escolhida. Só corpo (o `AppBar` e as abas são da
/// `AlunoShell`). O app não calcula nada: tudo é exibido como o servidor
/// mandou; nulo vira "—", nunca 0.
class BoletimPage extends ConsumerWidget {
  const BoletimPage({super.key});

  void _atualizar(WidgetRef ref) {
    ref.invalidate(turmasProvider);
    ref.invalidate(boletimProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LoadedAsyncView(
      valor: ref.watch(turmasProvider),
      aoTentarDeNovo: () => _atualizar(ref),
      // O aviso de dado antigo é o do boletim (abaixo), para não aparecer duas
      // vezes; só o caso "sem matrícula" mostra o das matrículas.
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
        return LoadedAsyncView(
          valor: ref.watch(boletimProvider),
          aoTentarDeNovo: () => ref.invalidate(boletimProvider),
          construir: (boletim, _) => RefreshIndicator(
            onRefresh: () async {
              _atualizar(ref);
              try {
                await ref.read(boletimProvider.future);
              } on Object {
                // O erro aparece na própria tela.
              }
            },
            child: _BoletimLista(boletim),
          ),
        );
      },
    );
  }
}

class _BoletimLista extends StatelessWidget {
  const _BoletimLista(this.boletim);

  final Boletim boletim;

  @override
  Widget build(BuildContext context) {
    return ListView(
      // Permite puxar para atualizar mesmo com pouco conteúdo.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _Resumo(boletim),
        for (final (indice, d) in boletim.disciplinas.indexed)
          _DisciplinaTile(
            // Linhas da grade sem registro do aluno vêm TODAS com id 0 (é o
            // normal): chave repetida quebraria a lista ao reconstruir. A
            // posição é única; as demais usam o id.
            key: ValueKey(
              d.alunoDisciplinaId > 0
                  ? 'disciplina-${d.alunoDisciplinaId}'
                  : 'grade-$indice',
            ),
            d,
          ),
      ],
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo(this.boletim);

  final Boletim boletim;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(boletim.nomeTurma, style: tema.textTheme.titleMedium),
            if (boletim.anoLetivo.isNotEmpty)
              Text(boletim.anoLetivo, style: tema.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // "Nota total" é a SOMA das notas finais (não é média).
                _Indicador(
                  chave: const ValueKey('nota-total'),
                  rotulo: 'Nota total',
                  valor: formatarNumero(boletim.notaTotal),
                ),
                _Indicador(
                  chave: const ValueKey('frequencia-geral'),
                  rotulo: 'Frequência geral',
                  valor: formatarPercentual(boletim.frequenciaGeral),
                ),
                _Indicador(
                  chave: const ValueKey('situacao-final'),
                  rotulo: 'Situação',
                  valor: boletim.situacaoFinal.isEmpty
                      ? _semValor
                      : boletim.situacaoFinal,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Mínimo para aprovação: nota '
              '${formatarNumero(boletim.notaMinimaAprovacao)} · frequência '
              '${formatarPercentual(boletim.frequenciaMinimaAprovacao)}',
              style: tema.textTheme.bodySmall,
            ),
            Text(
              'Gerado em ${formatarDataHora(boletim.geradoEm)}',
              style: tema.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({
    required this.chave,
    required this.rotulo,
    required this.valor,
  });

  final Key chave;
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Expanded(
      child: Column(
        key: chave,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: tema.textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(valor, style: tema.textTheme.titleLarge),
        ],
      ),
    );
  }
}

/// Uma disciplina. Tocar na linha abre os conteúdos (só se houver: id 0 e
/// dispensada não abrem); o botão de seta expande as etapas.
class _DisciplinaTile extends StatefulWidget {
  const _DisciplinaTile(this.disciplina, {super.key});

  final DisciplinaBoletim disciplina;

  @override
  State<_DisciplinaTile> createState() => _DisciplinaTileState();
}

class _DisciplinaTileState extends State<_DisciplinaTile> {
  bool _expandida = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.disciplina;
    final tema = Theme.of(context);
    final etapas = d.etapas ?? const <EtapaNota>[];
    final detalhes = [
      d.nomeModulo,
      if (d.cargaHoraria != null)
        '${formatarNumero(d.cargaHoraria, casas: 0)} h',
    ].where((t) => t.isNotEmpty).join(' · ');
    return Column(
      children: [
        ListTile(
          onTap: d.temConteudo
              ? () => context.push(
                  '/aluno/disciplinas/${d.alunoDisciplinaId}/conteudos',
                )
              : null,
          title: Text(d.nomeDisciplina),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (detalhes.isNotEmpty) Text(detalhes),
              // Texto do servidor, como veio (sem traduzir nem derivar).
              Text(d.situacao.isEmpty ? _semValor : d.situacao),
              if (d.notaRecuperacao != null)
                Text('Recuperação: ${formatarNumero(d.notaRecuperacao)}'),
              if (d.notaFinalComRecuperacao != null)
                Text(
                  'Final com recuperação: '
                  '${formatarNumero(d.notaFinalComRecuperacao)}',
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Nota final', style: tema.textTheme.labelSmall),
                  Text(
                    formatarNumero(d.notaFinal),
                    style: tema.textTheme.titleMedium,
                  ),
                ],
              ),
              if (etapas.isNotEmpty)
                IconButton(
                  key: const ValueKey('expandir-etapas'),
                  tooltip: _expandida ? 'Ocultar etapas' : 'Ver etapas',
                  icon: Icon(
                    _expandida ? Icons.expand_less : Icons.expand_more,
                  ),
                  onPressed: () => setState(() => _expandida = !_expandida),
                ),
            ],
          ),
        ),
        if (_expandida)
          for (final e in etapas)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              title: Text(e.nomeEtapa),
              trailing: Text(formatarNumero(e.nota)),
            ),
        const Divider(height: 1),
      ],
    );
  }
}
