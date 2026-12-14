import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
import '../../../data/models/aluno_boletim.dart';
import '../../../data/models/aluno_turma.dart';
import '../com_matricula.dart';
import '../matricula_selector.dart';
import '../conteudos/conteudos_page.dart';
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
    return ComMatricula(
      aoTentarDeNovo: () => _atualizar(ref),
      construir: (_) => LoadedAsyncView(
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
      ),
    );
  }
}

class _BoletimLista extends StatelessWidget {
  const _BoletimLista(this.boletim);

  final Boletim boletim;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    // Cabeçalho do módulo antes da primeira disciplina de cada sequência
    // (a ordem é a do servidor; só agrupa as vizinhas).
    String? moduloAnterior;
    return ListView(
      // Permite puxar para atualizar mesmo com pouco conteúdo.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        _CartaoTurma(boletim),
        _Resumo(boletim),
        for (final (indice, d) in boletim.disciplinas.indexed) ...[
          if (d.nomeModulo.trim().isNotEmpty && d.nomeModulo != moduloAnterior)
            TituloSecao(moduloAnterior = d.nomeModulo),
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
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Gerado em ${formatarDataHora(boletim.geradoEm)}',
            textAlign: TextAlign.center,
            style: tema.textTheme.bodySmall?.copyWith(
              color: tema.colorScheme.outline,
            ),
          ),
        ),
      ],
    );
  }
}

/// Curso e turma da matrícula em uso. Com mais de uma matrícula, tocar
/// abre a escolha (a mesma do botão do `AppBar`).
class _CartaoTurma extends ConsumerWidget {
  const _CartaoTurma(this.boletim);

  final Boletim boletim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final turmas = ref.watch(turmasProvider).value?.data ?? const [];
    TurmaAluno? atual;
    for (final t in turmas) {
      if (t.alunoTurmaId == boletim.alunoTurmaId) atual = t;
    }
    final curso = atual?.curso.trim() ?? '';
    final variasMatriculas = turmas.length > 1;
    return Cartao(
      margem: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      aoTocar: variasMatriculas ? () => abrirMatriculas(context) : null,
      child: Row(
        children: [
          const IconeQuadrado(Icons.school_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (curso.isNotEmpty)
                  Text(curso, style: tema.textTheme.titleSmall),
                // Turma e ano em textos separados, como vieram.
                DefaultTextStyle.merge(
                  style: curso.isEmpty
                      ? tema.textTheme.titleSmall
                      : tema.textTheme.bodySmall?.copyWith(
                          color: tema.colorScheme.outline,
                        ),
                  child: Wrap(
                    children: [
                      Text(boletim.nomeTurma),
                      if (boletim.anoLetivo.trim().isNotEmpty) ...[
                        const Text(' · '),
                        Text(boletim.anoLetivo),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (variasMatriculas)
            Icon(Icons.expand_more, color: tema.colorScheme.outline),
        ],
      ),
    );
  }
}

/// Resumo no cartão em degradê da marca. Os textos são os do servidor.
class _Resumo extends StatelessWidget {
  const _Resumo(this.boletim);

  final Boletim boletim;

  @override
  Widget build(BuildContext context) {
    return ResumoMarca(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Situação como veio do servidor, numa etiqueta translúcida.
          DecoratedBox(
            key: const ValueKey('situacao-final'),
            decoration: const BoxDecoration(
              color: Color(0x40FFFFFF),
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                boletim.situacaoFinal.isEmpty
                    ? _semValor
                    : boletim.situacaoFinal,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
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
                rotulo: 'Frequência',
                valor: formatarPercentual(boletim.frequenciaGeral),
              ),
              _Indicador(
                chave: const ValueKey('minimos'),
                rotulo: 'Mínimo',
                valor:
                    '${formatarNumero(boletim.notaMinimaAprovacao)} · '
                    '${formatarPercentual(boletim.frequenciaMinimaAprovacao)}',
                menor: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({
    required this.chave,
    required this.rotulo,
    required this.valor,
    this.menor = false,
  });

  final Key chave;
  final String rotulo;
  final String valor;

  /// Valor composto (os mínimos): um pouco menor.
  final bool menor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        key: chave,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rotulo,
            style: const TextStyle(fontSize: 12, color: Color(0xEBFFFFFF)),
          ),
          const SizedBox(height: 2),
          Text(
            valor,
            style: TextStyle(
              fontSize: menor ? 15 : 24,
              height: menor ? 1.9 : null,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Uma disciplina, num cartão. Tocar abre os conteúdos (só se houver: id 0 e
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
    final carga = d.cargaHoraria == null
        ? ''
        : '${formatarNumero(d.cargaHoraria, casas: 0)} h';
    final semNota = d.notaFinal == null;
    return Cartao(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            onTap: d.temConteudo
                ? () => context.push(
                    caminhoDosConteudos(d.alunoDisciplinaId, d.nomeDisciplina),
                  )
                : null,
            title: Text(
              d.nomeDisciplina,
              style: tema.textTheme.titleSmall?.copyWith(fontSize: 15),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (carga.isNotEmpty) Text(carga),
                const SizedBox(height: 6),
                // Texto do servidor, como veio (sem traduzir nem derivar):
                // por isso a etiqueta tem sempre o mesmo tom.
                Etiqueta(d.situacao.isEmpty ? _semValor : d.situacao),
                if (d.notaRecuperacao != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Recuperação: ${formatarNumero(d.notaRecuperacao)}',
                    ),
                  ),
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
                    Text(
                      formatarNumero(d.notaFinal),
                      style: tema.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: semNota ? tema.colorScheme.outline : null,
                      ),
                    ),
                    Text('Nota final', style: tema.textTheme.labelSmall),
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
          if (_expandida) ...[
            const Divider(height: 1, indent: 16, endIndent: 16),
            for (final e in etapas)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: Text(e.nomeEtapa),
                trailing: Text(
                  formatarNumero(e.nota),
                  style: tema.textTheme.titleSmall,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
