import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
import '../../../data/models/aluno_conteudo.dart';
import '../../shell/router.dart' show rotaBoletim;
import '../loaded_async_view.dart';
import 'conteudos_providers.dart';

const _semValor = '—';
const _tituloPadrao = 'Conteúdos';

/// Nome da query com o nome da disciplina (só para o título; opcional).
const conteudosParametroNome = 'nome';

/// Caminho da tela de conteúdos de uma disciplina, com o nome na query (o
/// link direto, sem o nome, continua funcionando: o título cai em
/// "Conteúdos").
String caminhoDosConteudos(int alunoDisciplinaId, String nomeDisciplina) => Uri(
  path: '/aluno/disciplinas/$alunoDisciplinaId/conteudos',
  queryParameters: nomeDisciplina.trim().isEmpty
      ? null
      : {conteudosParametroNome: nomeDisciplina},
).toString();

/// Aulas ministradas de UMA disciplina do aluno, da mais recente para a mais
/// antiga, com o conteúdo e a presença dele. Tela cheia (fora da casca das
/// abas): tem `AppBar` e botão de voltar.
///
/// Com `alunoDisciplinaId <= 0` (linha da grade sem registro do aluno) não há
/// o que buscar: mostra "Sem conteúdo disponível" e nunca chama a API (o
/// servidor responderia `404`).
class ConteudosPage extends ConsumerWidget {
  const ConteudosPage({
    super.key,
    required this.alunoDisciplinaId,
    this.nomeDisciplina,
  });

  /// Lê o id (path) e o nome (query `nome`) da rota. Id ilegível vira 0.
  factory ConteudosPage.daRota(GoRouterState state) => ConteudosPage(
    alunoDisciplinaId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
    nomeDisciplina: state.uri.queryParameters[conteudosParametroNome],
  );

  final int alunoDisciplinaId;
  final String? nomeDisciplina;

  /// Volta para a tela anterior; em link direto (sem tela anterior) vai ao
  /// boletim, que é de onde se chega aqui.
  void _voltar(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaBoletim);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nome = nomeDisciplina?.trim() ?? '';
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _voltar(context)),
        title: Text(nome.isEmpty ? _tituloPadrao : nome),
      ),
      body: alunoDisciplinaId <= 0
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Sem conteúdo disponível',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : LoadedAsyncView(
              valor: ref.watch(conteudosProvider(alunoDisciplinaId)),
              aoTentarDeNovo: () =>
                  ref.invalidate(conteudosProvider(alunoDisciplinaId)),
              construir: (aulas, _) => RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(conteudosProvider(alunoDisciplinaId));
                  try {
                    await ref.read(conteudosProvider(alunoDisciplinaId).future);
                  } on Object {
                    // O erro aparece na própria tela.
                  }
                },
                child: _ConteudosLista(aulas),
              ),
            ),
    );
  }
}

/// Mais recentes primeiro; mesma data mantém a ordem do servidor.
List<ConteudoAula> _maisRecentesPrimeiro(List<ConteudoAula> aulas) {
  final comPosicao = aulas.indexed.toList()
    ..sort((a, b) {
      final porData = b.$2.data.compareTo(a.$2.data);
      return porData != 0 ? porData : a.$1.compareTo(b.$1);
    });
  return [for (final (_, aula) in comPosicao) aula];
}

class _ConteudosLista extends StatelessWidget {
  const _ConteudosLista(this.aulas);

  final List<ConteudoAula> aulas;

  @override
  Widget build(BuildContext context) {
    if (aulas.isEmpty) {
      return ListView(
        // Permite puxar para atualizar mesmo sem nada para mostrar.
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Nenhum conteúdo registrado.')),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      children: [
        // Sem chave: aulas podem repetir data e conteúdo, e as linhas não
        // têm estado.
        for (final aula in _maisRecentesPrimeiro(aulas)) _AulaLinha(aula),
      ],
    );
  }
}

/// Rótulo da presença. `Falta` e `FaltaJustificada` são distintos; valor
/// desconhecido aparece como veio; vazio vira "—".
String _rotuloPresenca(String presenca) => switch (presenca) {
  'Presente' => 'Presente',
  'Falta' => 'Falta',
  'FaltaJustificada' => 'Falta justificada',
  'Indefinido' => 'Não registrada',
  final outro when outro.trim().isEmpty => _semValor,
  final outro => outro,
};

/// Tom da etiqueta de presença (a presença é um valor fixo da API, não um
/// texto livre); valor desconhecido fica neutro.
Tom _tomPresenca(String presenca) => switch (presenca) {
  'Presente' => Tom.sucesso,
  'Falta' => Tom.erro,
  'FaltaJustificada' => Tom.aviso,
  _ => Tom.neutro,
};

class _AulaLinha extends StatelessWidget {
  const _AulaLinha(this.aula);

  final ConteudoAula aula;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final conteudo = aula.conteudo;
    return Cartao(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conteudo ?? 'Conteúdo não informado pelo professor.',
                  style: conteudo == null
                      ? tema.textTheme.bodyMedium?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: tema.colorScheme.outline,
                        )
                      : tema.textTheme.titleSmall?.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  formatarData(aula.data),
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Etiqueta(
            _rotuloPresenca(aula.presenca),
            tom: _tomPresenca(aula.presenca),
          ),
        ],
      ),
    );
  }
}
