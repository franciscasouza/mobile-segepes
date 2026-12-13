import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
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
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        _Resumo(frequencia),
        if (frequencia.disciplinas.isNotEmpty)
          const TituloSecao('Por disciplina'),
        // Linhas da grade sem registro vêm todas com id 0 (e uma disciplina
        // pode se repetir): o id não é chave. As linhas não têm estado, então
        // a posição basta.
        for (final (indice, d) in frequencia.disciplinas.indexed)
          _DisciplinaLinha(
            key: ValueKey('frequencia-$indice'),
            d,
            minimo: frequencia.frequenciaMinimaAprovacao,
          ),
      ],
    );
  }
}

/// Percentual (0 a 100) como fração de 0 a 1, para desenhar a barra.
double? _fracao(num? percentual) =>
    percentual == null ? null : (percentual / 100).clamp(0, 1).toDouble();

class _Resumo extends StatelessWidget {
  const _Resumo(this.frequencia);

  final Frequencia frequencia;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final geral = _fracao(frequencia.frequenciaGeral);
    return Cartao(
      margem: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 92,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: geral ?? 0,
                  strokeWidth: 9,
                  strokeCap: StrokeCap.round,
                  backgroundColor: coresDoTom(context, Tom.neutro).fundo,
                ),
                Center(
                  child: Icon(
                    Icons.fact_check_outlined,
                    color: tema.colorScheme.primary,
                    size: 30,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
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
                      estilo: tema.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Valor(
                      chave: const ValueKey('frequencia-minima'),
                      rotulo: 'Mínimo exigido',
                      valor: formatarPercentual(
                        frequencia.frequenciaMinimaAprovacao,
                      ),
                      estilo: tema.textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Gerado em ${formatarDataHora(frequencia.geradoEm)}',
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
        ],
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
    final tema = Theme.of(context);
    return Expanded(
      child: Column(
        key: chave,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rotulo,
            style: tema.textTheme.labelMedium?.copyWith(
              color: tema.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 2),
          Text(valor, style: estilo),
        ],
      ),
    );
  }
}

/// Uma disciplina: números do servidor e uma barra com o percentual dele e
/// um traço no mínimo exigido. A barra só desenha os números que vieram; a
/// tela não conclui se está acima ou abaixo do mínimo.
class _DisciplinaLinha extends StatelessWidget {
  const _DisciplinaLinha(this.disciplina, {super.key, required this.minimo});

  final FrequenciaDisciplina disciplina;
  final num minimo;

  @override
  Widget build(BuildContext context) {
    final d = disciplina;
    final tema = Theme.of(context);
    final estilo = tema.textTheme.titleMedium;
    // Dispensada: o servidor manda nulos; se algum número viesse, ainda assim
    // não faz sentido mostrá-lo.
    final percentual = d.dispensado ? null : _fracao(d.percentualFrequencia);
    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.nomeDisciplina,
                  style: tema.textTheme.titleSmall?.copyWith(fontSize: 15),
                ),
              ),
              if (d.dispensado) const Etiqueta('Dispensado'),
            ],
          ),
          const SizedBox(height: 10),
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
          if (percentual != null) ...[
            const SizedBox(height: 10),
            BarraProgresso(valor: percentual, marca: _fracao(minimo)),
          ],
        ],
      ),
    );
  }
}
