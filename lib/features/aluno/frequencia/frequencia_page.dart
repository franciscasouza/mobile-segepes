import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../data/models/aluno_frequencia.dart';
import '../boletim/boletim_providers.dart';
import '../com_matricula.dart';
import '../loaded_async_view.dart';
import 'frequencia_providers.dart';

/// Frequência da matrícula escolhida. Só corpo (o `AppBar` e as abas são da
/// `AlunoShell`). O app não calcula nada: aulas, faltas e percentuais são
/// exibidos como o servidor mandou; nulo vira "—", nunca 0 (o zero de
/// verdade, p. ex. `totalFaltas == 0`, aparece como `0`).
class FrequenciaPage extends ConsumerWidget {
  const FrequenciaPage({super.key});

  void _atualizar(WidgetRef ref) {
    ref.invalidate(turmasProvider);
    ref.invalidate(frequenciaProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ComMatricula(
      aoTentarDeNovo: () => _atualizar(ref),
      construir: (_) => LoadedAsyncView(
        valor: ref.watch(frequenciaProvider),
        aoTentarDeNovo: () => ref.invalidate(frequenciaProvider),
        construir: (frequencia, _) => RefreshIndicator(
          onRefresh: () async {
            _atualizar(ref);
            try {
              await ref.read(frequenciaProvider.future);
            } on Object {
              // O erro aparece na própria tela.
            }
          },
          child: _FrequenciaLista(frequencia),
        ),
      ),
    );
  }
}

class _FrequenciaLista extends StatelessWidget {
  const _FrequenciaLista(this.frequencia);

  final Frequencia frequencia;

  @override
  Widget build(BuildContext context) {
    return ListView(
      // Permite puxar para atualizar mesmo com pouco conteúdo.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _Resumo(frequencia),
        // Linhas da grade sem registro vêm todas com id 0 (e uma disciplina
        // pode se repetir): o id não é chave. As linhas não têm estado, então
        // a posição basta.
        for (final (indice, d) in frequencia.disciplinas.indexed)
          _DisciplinaLinha(key: ValueKey('frequencia-$indice'), d),
      ],
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo(this.frequencia);

  final Frequencia frequencia;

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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Valor(
                  chave: const ValueKey('frequencia-geral'),
                  rotulo: 'Frequência geral',
                  valor: formatarPercentual(frequencia.frequenciaGeral),
                  estilo: tema.textTheme.titleLarge,
                ),
                _Valor(
                  chave: const ValueKey('frequencia-minima'),
                  rotulo: 'Mínimo exigido',
                  valor: formatarPercentual(
                    frequencia.frequenciaMinimaAprovacao,
                  ),
                  estilo: tema.textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Gerado em ${formatarDataHora(frequencia.geradoEm)}',
              style: tema.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Rótulo pequeno e, abaixo, o valor (o último `Text` do bloco).
class _Valor extends StatelessWidget {
  const _Valor({
    required this.chave,
    required this.rotulo,
    required this.valor,
    this.estilo,
  });

  final Key chave;
  final String rotulo;
  final String valor;
  final TextStyle? estilo;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        key: chave,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(valor, style: estilo),
        ],
      ),
    );
  }
}

class _DisciplinaLinha extends StatelessWidget {
  const _DisciplinaLinha(this.disciplina, {super.key});

  final FrequenciaDisciplina disciplina;

  @override
  Widget build(BuildContext context) {
    final d = disciplina;
    final tema = Theme.of(context);
    final estilo = tema.textTheme.titleMedium;
    // Dispensada: o servidor manda nulos; se algum número viesse, ainda assim
    // não faz sentido mostrá-lo.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.nomeDisciplina, style: tema.textTheme.bodyLarge),
              if (d.dispensado)
                Text('Dispensado', style: tema.textTheme.bodySmall),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Valor(
                    chave: const ValueKey('aulas'),
                    rotulo: 'Aulas',
                    valor: formatarNumero(
                      d.dispensado ? null : d.totalAulas,
                      casas: 0,
                    ),
                    estilo: estilo,
                  ),
                  _Valor(
                    chave: const ValueKey('faltas'),
                    rotulo: 'Faltas',
                    valor: formatarNumero(
                      d.dispensado ? null : d.totalFaltas,
                      casas: 0,
                    ),
                    estilo: estilo,
                  ),
                  _Valor(
                    chave: const ValueKey('percentual'),
                    rotulo: 'Frequência',
                    valor: formatarPercentual(
                      d.dispensado ? null : d.percentualFrequencia,
                    ),
                    estilo: estilo,
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
