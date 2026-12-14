import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../data/models/professor.dart';
import '../aluno/loaded_async_view.dart';
import '../../data/fila/operacao.dart';
import 'componentes_professor.dart';
import 'fila_providers.dart';
import 'professor_providers.dart';
import 'textos_professor.dart';

const _semValor = '—';

enum _Painel { aulas, alunos, avaliacoes, resultados }

/// Diário de uma disciplina, a partir do pacote guardado no aparelho:
/// aulas, alunos, avaliações e, sob demanda, o boletim (resultados).
class DisciplinaPage extends ConsumerStatefulWidget {
  const DisciplinaPage({super.key, required this.disciplinaId});

  factory DisciplinaPage.daRota(GoRouterState state) => DisciplinaPage(
    disciplinaId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
  );

  final int disciplinaId;

  @override
  ConsumerState<DisciplinaPage> createState() => _DisciplinaPageState();
}

class _DisciplinaPageState extends ConsumerState<DisciplinaPage> {
  _Painel _painel = _Painel.aulas;

  @override
  Widget build(BuildContext context) {
    final id = widget.disciplinaId;
    final pacote = ref.watch(pacoteProvider(id));
    final titulo = pacote.value?.data.disciplina.nome ?? 'Disciplina';
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: LoadedAsyncView(
        valor: pacote,
        aoTentarDeNovo: () => ref.invalidate(pacoteProvider(id)),
        construir: (p, _) => RefreshIndicator(
          onRefresh: () async {
            // Antes de baixar, envia o que está na fila (guia §8): o pacote
            // novo não pode esconder um lançamento local ainda não enviado.
            await ref.read(filaProvider.notifier).sincronizar(forcar: true);
            ref.invalidate(pacoteProvider(id));
            if (_painel == _Painel.resultados) {
              ref.invalidate(resultadosProvider(id));
            }
            try {
              await ref.read(pacoteProvider(id).future);
            } on Object {
              // O erro aparece na própria tela.
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 4, bottom: 16),
            children: [
              _Cabecalho(p),
              if (p.bloqueio != null) AvisoBloqueio(p.bloqueio!),
              if (p.pendenciasFrequencia.isNotEmpty)
                Aviso(
                  icone: Icons.fact_check_outlined,
                  titulo: 'Chamada incompleta em meses anteriores',
                  texto: p.pendenciasFrequencia
                      .map(
                        (m) =>
                            '${nomeDoMes(m.mes, m.ano)}: '
                            '${m.lancamentosFaltando} faltando',
                      )
                      .join('\n'),
                ),
              _Segmentos(
                atual: _painel,
                aoEscolher: (v) => setState(() => _painel = v),
              ),
              ...switch (_painel) {
                _Painel.aulas => _aulas(context, p),
                _Painel.alunos => _alunos(context, p),
                _Painel.avaliacoes => _avaliacoes(context, p),
                _Painel.resultados => [_Resultados(disciplinaId: id)],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _aulas(BuildContext context, PacoteDisciplina p) {
    if (p.aulas.isEmpty) {
      return const [
        _Vazio('Nenhuma aula nesta janela (últimos 30 dias e próximos 14).'),
      ];
    }
    // Mais recentes primeiro; o pacote vem por data e id.
    final aulas = p.aulas.reversed.toList();
    final naFila = {
      for (final o in ref.watch(filaProvider).operacoes)
        if (o.tipo != TipoOperacao.nota) o.alvoId,
    };
    return [
      for (final a in aulas)
        _CartaoAula(
          key: ValueKey('aula-${a.id}'),
          aula: a,
          naFila: naFila.contains(a.id),
          aoTocar: () => context.push(caminhoAula(p.disciplina.id, a.id)),
        ),
    ];
  }

  List<Widget> _alunos(BuildContext context, PacoteDisciplina p) {
    if (p.alunos.isEmpty) return const [_Vazio('Nenhum aluno no diário.')];
    final tema = Theme.of(context);
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    return [
      Cartao(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          children: [
            for (final a in p.alunos)
              Padding(
                key: ValueKey('aluno-${a.alunoDisciplinaId}'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    AvatarAluno(a.nome, apagado: a.situacao != 'Cursando'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.nome, style: tema.textTheme.titleSmall),
                          if (a.entradaEm != null)
                            Text(
                              'Entrou em ${formatarData(a.entradaEm!)}',
                              style: sub,
                            ),
                          if (a.saidaEm != null)
                            Text(
                              'Saiu em ${formatarData(a.saidaEm!)}',
                              style: sub,
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      children: [
                        if (a.situacao.isNotEmpty && a.situacao != 'Cursando')
                          Etiqueta(a.situacao),
                        if (a.dispensado) const Etiqueta('Dispensado'),
                        if (a.fichaFechada) const Etiqueta('Ficha fechada'),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _avaliacoes(BuildContext context, PacoteDisciplina p) {
    final tema = Theme.of(context);
    final maxima = p.parametros.notaMaxima;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(
          'Pontos distribuídos: ${formatarNumero(p.pontosDistribuidos)}'
          '${maxima == null ? '' : ' de ${formatarNumero(maxima)}'}',
          style: tema.textTheme.bodyMedium,
        ),
      ),
      if (p.avaliacoes.isEmpty)
        const _Vazio('Nenhuma avaliação cadastrada.')
      else
        for (final a in p.avaliacoes)
          _CartaoAvaliacao(
            key: ValueKey('avaliacao-${a.id}'),
            avaliacao: a,
            aoTocar: () =>
                context.push(caminhoAvaliacao(p.disciplina.id, a.id)),
          ),
    ];
  }
}

class _Cabecalho extends StatelessWidget {
  const _Cabecalho(this.p);

  final PacoteDisciplina p;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final d = p.disciplina;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              d.turma.nome,
              if (d.modulo.nome.isNotEmpty) d.modulo.nome,
              if (d.periodo.nome.isNotEmpty) d.periodo.nome,
            ].join(' · '),
            style: tema.textTheme.bodyMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Text(
              'Atualizado em ${formatarDataHora(p.geradoEm)}',
              style: tema.textTheme.bodySmall?.copyWith(
                color: tema.colorScheme.outline,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Controle segmentado do protótipo (Aulas, Alunos, Avaliações, Resultados).
class _Segmentos extends StatelessWidget {
  const _Segmentos({required this.atual, required this.aoEscolher});

  final _Painel atual;
  final ValueChanged<_Painel> aoEscolher;

  static const _rotulos = {
    _Painel.aulas: 'Aulas',
    _Painel.alunos: 'Alunos',
    _Painel.avaliacoes: 'Avaliações',
    _Painel.resultados: 'Resultados',
  };

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final fundo = coresDoTom(context, Tom.neutro).fundo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fundo,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              for (final p in _Painel.values)
                Expanded(
                  child: Semantics(
                    selected: p == atual,
                    button: true,
                    child: GestureDetector(
                      key: ValueKey('painel-${p.name}'),
                      onTap: () => aoEscolher(p),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p == atual
                              ? tema.colorScheme.surface
                              : const Color(0x00000000),
                          borderRadius: const BorderRadius.all(
                            Radius.circular(8),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              _rotulos[p]!,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p == atual
                                    ? tema.colorScheme.primary
                                    : tema.colorScheme.outline,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartaoAula extends StatelessWidget {
  const _CartaoAula({
    super.key,
    required this.aula,
    required this.aoTocar,
    this.naFila = false,
  });

  final Aula aula;
  final bool naFila;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final conteudo = aula.conteudo?.trim() ?? '';
    final qtd = aula.quantidadeAulas == 1
        ? '1 aula'
        : '${aula.quantidadeAulas} aulas';
    return Cartao(
      aoTocar: aoTocar,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conteudo.isEmpty ? 'Sem conteúdo registrado' : conteudo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: conteudo.isEmpty
                      ? tema.textTheme.bodyMedium?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: tema.colorScheme.outline,
                        )
                      : tema.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    formatarData(aula.data),
                    qtd,
                    if (aula.origem != 'Regular') rotuloOrigemAula(aula.origem),
                  ].join(' · '),
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Etiqueta(
                rotuloStatusAula(aula.status),
                tom: aula.cancelada ? Tom.erro : Tom.neutro,
              ),
              if (naFila)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Etiqueta('Não enviada', tom: Tom.aviso),
                ),
              if (!aula.chamada.podeLancar && !aula.cancelada)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    Icons.lock_outline,
                    size: 18,
                    semanticLabel: 'Chamada bloqueada',
                    color: tema.colorScheme.outline,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CartaoAvaliacao extends StatelessWidget {
  const _CartaoAvaliacao({
    super.key,
    required this.avaliacao,
    required this.aoTocar,
  });

  final Avaliacao avaliacao;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final a = avaliacao;
    return Cartao(
      aoTocar: aoTocar,
      child: Row(
        children: [
          IconeQuadrado(
            Icons.grading_outlined,
            tom: a.podeLancar ? Tom.info : Tom.neutro,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.titulo, style: tema.textTheme.titleSmall),
                Text(
                  [
                    if (a.tipo.isNotEmpty) a.tipo,
                    'vale ${formatarNumero(a.valor)}',
                    if (a.data != null) formatarData(a.data!),
                  ].join(' · '),
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${a.notas.length} notas',
                style: tema.textTheme.labelMedium,
              ),
              if (a.recuperacao)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Etiqueta('Recuperação', tom: Tom.aviso),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Boletim da disciplina (§3.5): só carrega quando o painel é aberto.
class _Resultados extends ConsumerWidget {
  const _Resultados({required this.disciplinaId});

  final int disciplinaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(resultadosProvider(disciplinaId));
    final tema = Theme.of(context);
    return SizedBox(
      // Cabe na rolagem da página: a lista não rola sozinha.
      child: valor.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text(
                'Não foi possível carregar os resultados.',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(resultadosProvider(disciplinaId)),
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
        data: (r) {
          final dados = r.data;
          if (dados.alunos.isEmpty) {
            return const _Vazio('Nenhum aluno no boletim.');
          }
          final sub = tema.textTheme.bodySmall?.copyWith(
            color: tema.colorScheme.outline,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AtualizadoEm(dados.geradoEm),
              for (final a in dados.alunos)
                Cartao(
                  key: ValueKey('resultado-${a.alunoDisciplinaId}'),
                  child: Row(
                    children: [
                      AvatarAluno(a.nome),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.nome, style: tema.textTheme.titleSmall),
                            Text(
                              'Nota total ${formatarNumero(a.notaTotal)} · '
                              'frequência '
                              '${formatarPercentual(a.percentualFrequencia)}',
                              style: sub,
                            ),
                            if ((a.situacao ?? '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              // Rótulo do servidor, como veio (um só tom).
                              Etiqueta(a.situacao!),
                            ],
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatarNumero(a.notaFinal),
                            style: tema.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: a.notaFinal == null
                                  ? tema.colorScheme.outline
                                  : null,
                            ),
                          ),
                          Text('Nota final', style: tema.textTheme.labelSmall),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Vazio extends StatelessWidget {
  const _Vazio(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Text(
        texto.isEmpty ? _semValor : texto,
        style: tema.textTheme.bodyMedium?.copyWith(
          color: tema.colorScheme.outline,
        ),
      ),
    );
  }
}
