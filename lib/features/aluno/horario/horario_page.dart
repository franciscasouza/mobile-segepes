import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
import '../../../data/models/aluno_horario.dart';
import '../boletim/boletim_providers.dart';
import '../com_matricula.dart';
import '../loaded_async_view.dart';
import 'horario_providers.dart';

const _semValor = '—';

/// Horário (grade semanal) da matrícula escolhida. Só corpo (o `AppBar` e as
/// abas são da `AlunoShell`). Agrupa por dia (0 = domingo ... 6 = sábado, o
/// número do servidor; o texto `diaSemanaNome` dele não é usado) e ordena por
/// hora dentro do dia.
class HorarioPage extends ConsumerWidget {
  const HorarioPage({super.key});

  void _atualizar(WidgetRef ref) {
    ref.invalidate(turmasProvider);
    ref.invalidate(horarioProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ComMatricula(
      aoTentarDeNovo: () => _atualizar(ref),
      construir: (_) => LoadedAsyncView(
        valor: ref.watch(horarioProvider),
        aoTentarDeNovo: () => ref.invalidate(horarioProvider),
        construir: (itens, _) => RefreshIndicator(
          onRefresh: () async {
            _atualizar(ref);
            try {
              await ref.read(horarioProvider.future);
            } on Object {
              // O erro aparece na própria tela.
            }
          },
          child: _HorarioLista(itens),
        ),
      ),
    );
  }
}

/// Minutos desde a meia-noite de um `HH:mm` (horário de parede, sem fuso);
/// `null` se o texto não for uma hora.
int? _minutos(String hora) {
  final m = RegExp(r'^\s*(\d{1,2}):(\d{2})').firstMatch(hora);
  if (m == null) return null;
  final h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

/// Itens por dia, na ordem 0..6 (números fora disso vão depois, juntos, sob
/// "—"). Dentro do dia, por hora; hora ilegível no fim; empate mantém a ordem
/// do servidor.
List<({int dia, List<HorarioItem> itens})> _agrupar(List<HorarioItem> itens) {
  final porDia = <int, List<(int, HorarioItem)>>{};
  for (final (posicao, item) in itens.indexed) {
    final dia = item.diaSemana >= 0 && item.diaSemana <= 6
        ? item.diaSemana
        : -1;
    porDia.putIfAbsent(dia, () => []).add((posicao, item));
  }
  // -1 (fora de 0..6) fica por último.
  final dias = porDia.keys.toList()
    ..sort((a, b) => (a < 0 ? 99 : a).compareTo(b < 0 ? 99 : b));
  return [
    for (final dia in dias)
      (
        dia: dia,
        itens:
            (porDia[dia]!..sort((a, b) {
                  final ma = _minutos(a.$2.hora) ?? 24 * 60;
                  final mb = _minutos(b.$2.hora) ?? 24 * 60;
                  return ma != mb ? ma.compareTo(mb) : a.$1.compareTo(b.$1);
                }))
                .map((e) => e.$2)
                .toList(),
      ),
  ];
}

class _HorarioLista extends StatelessWidget {
  const _HorarioLista(this.itens);

  final List<HorarioItem> itens;

  @override
  Widget build(BuildContext context) {
    if (itens.isEmpty) {
      return ListView(
        // Permite puxar para atualizar mesmo sem nada para mostrar.
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Nenhum horário cadastrado.')),
          ),
        ],
      );
    }
    final tema = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        for (final grupo in _agrupar(itens))
          // Um bloco por dia (chave = o dia, único). Os itens não têm chave:
          // podem se repetir (mesmo dia, hora e disciplina) e não têm estado.
          Column(
            key: ValueKey('dia-${grupo.dia}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  grupo.dia < 0 ? _semValor : diaDaSemana(grupo.dia),
                  style: tema.textTheme.titleMedium,
                ),
              ),
              for (final item in grupo.itens) _Aula(item),
            ],
          ),
      ],
    );
  }
}

/// Uma aula: a hora à esquerda e a disciplina num cartão com a faixa azul.
class _Aula extends StatelessWidget {
  const _Aula(this.item);

  final HorarioItem item;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 52,
              child: Padding(
                padding: const EdgeInsets.only(top: 14, right: 8),
                child: Text(
                  item.hora.trim().isEmpty ? _semValor : item.hora,
                  textAlign: TextAlign.right,
                  style: tema.textTheme.titleSmall,
                ),
              ),
            ),
            Expanded(
              child: Cartao(
                margem: EdgeInsets.zero,
                padding: EdgeInsets.zero,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: tema.colorScheme.primary,
                        width: 4,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Text(
                      item.nomeDisciplina,
                      style: tema.textTheme.titleSmall?.copyWith(fontSize: 15),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
