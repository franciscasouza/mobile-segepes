import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/app_exception.dart';
import '../../core/ui/componentes.dart';
import '../../core/ui/error_view.dart';
import '../../core/ui/loading_view.dart';
import '../auth/auth_controller.dart';
import 'componentes_professor.dart';
import 'professor_providers.dart';
import 'textos_professor.dart';

/// Aba "Hoje" do professor: as aulas do dia e as pendências de frequência,
/// a partir dos pacotes das disciplinas. Só leitura nesta etapa: lançar
/// chamada e notas chega com a fila offline.
class HojePage extends ConsumerWidget {
  const HojePage({super.key});

  Future<void> _atualizar(WidgetRef ref) async {
    ref.invalidate(disciplinasProfessorProvider);
    ref.invalidate(pacoteProvider);
    try {
      await ref.read(resumoDoDiaProvider.future);
    } on Object {
      // O erro aparece na própria tela.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumo = ref.watch(resumoDoDiaProvider);
    return resumo.when(
      skipLoadingOnRefresh: true,
      loading: () => const LoadingView(),
      error: (erro, _) => ErrorView(
        erro is AppException
            ? erro
            : const AppException(code: AppErrorCode.desconhecido, message: ''),
        aoTentarDeNovo: () => _atualizar(ref),
      ),
      data: (r) => RefreshIndicator(
        onRefresh: () => _atualizar(ref),
        child: _Conteudo(r),
      ),
    );
  }
}

class _Conteudo extends ConsumerWidget {
  const _Conteudo(this.resumo);

  final ResumoDoDia resumo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final hoje = ref.watch(hojeProvider)();
    final estado = ref.watch(authControllerProvider);
    final nome = estado is Autenticado ? estado.me?.nome.trim() ?? '' : '';
    final primeiroNome = nome.isEmpty ? '' : nome.split(RegExp(r'\s+')).first;
    final data = DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(hoje);
    final aulas = [...resumo.aulas]
      ..sort((a, b) => a.disciplina.nome.compareTo(b.disciplina.nome));
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        ResumoMarca(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data[0].toUpperCase() + data.substring(1),
                style: const TextStyle(fontSize: 13, color: Color(0xEBFFFFFF)),
              ),
              const SizedBox(height: 2),
              Text(
                primeiroNome.isEmpty ? 'Olá!' : 'Olá, $primeiroNome',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _Numero('Aulas hoje', aulas.length),
                  _Numero('Meses pendentes', _mesesPendentes(resumo)),
                ],
              ),
            ],
          ),
        ),
        if (resumo.falhas > 0)
          Aviso(
            icone: Icons.cloud_off_outlined,
            titulo: resumo.falhas == 1
                ? 'Não foi possível carregar 1 disciplina.'
                : 'Não foi possível carregar ${resumo.falhas} disciplinas.',
            texto: 'Puxe para atualizar quando houver conexão.',
          ),
        const TituloSecao('Aulas de hoje'),
        if (aulas.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(
              'Nenhuma aula hoje.',
              style: tema.textTheme.bodyMedium?.copyWith(
                color: tema.colorScheme.outline,
              ),
            ),
          )
        else
          for (final a in aulas) _AulaDeHoje(a),
        if (resumo.pendencias.isNotEmpty) ...[
          const TituloSecao('Chamadas pendentes'),
          for (final p in resumo.pendencias)
            for (final m in p.pendencias)
              Cartao(
                aoTocar: () => context.push(caminhoDisciplina(p.disciplina.id)),
                child: Row(
                  children: [
                    const IconeQuadrado(
                      Icons.fact_check_outlined,
                      tom: Tom.erro,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.disciplina.nome,
                            style: tema.textTheme.titleSmall,
                          ),
                          Text(
                            '${p.disciplina.turma.nome} · '
                            '${nomeDoMes(m.mes, m.ano)}',
                            style: tema.textTheme.bodySmall?.copyWith(
                              color: tema.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Etiqueta(
                      m.lancamentosFaltando == 1
                          ? '1 faltando'
                          : '${m.lancamentosFaltando} faltando',
                      tom: Tom.erro,
                    ),
                  ],
                ),
              ),
        ],
      ],
    );
  }

  static int _mesesPendentes(ResumoDoDia r) =>
      r.pendencias.fold(0, (soma, p) => soma + p.pendencias.length);
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor);

  final String rotulo;
  final int valor;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          rotulo,
          style: const TextStyle(fontSize: 12, color: Color(0xEBFFFFFF)),
        ),
        Text(
          '$valor',
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _AulaDeHoje extends StatelessWidget {
  const _AulaDeHoje(this.item);

  final AulaDoDia item;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final aula = item.aula;
    final d = item.disciplina;
    final qtd = aula.quantidadeAulas == 1
        ? '1 aula'
        : '${aula.quantidadeAulas} aulas';
    return Cartao(
      aoTocar: () => context.push(caminhoAula(d.id, aula.id)),
      child: Row(
        children: [
          const IconeQuadrado(Icons.menu_book_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.nome, style: tema.textTheme.titleSmall),
                Text(
                  '${d.turma.nome} · $qtd',
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          Etiqueta(
            rotuloStatusAula(aula.status),
            tom: aula.cancelada ? Tom.erro : Tom.info,
          ),
        ],
      ),
    );
  }
}
