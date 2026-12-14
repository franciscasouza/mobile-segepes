import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../data/cache/cached_fetch.dart';
import '../../data/models/professor.dart';
import '../aluno/boletim/boletim_providers.dart' show identidadeSessaoProvider;

// Sem repetição automática: quem repete é o usuário ("Tentar novamente").
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Disciplinas do professor (§3.1).
final disciplinasProfessorProvider =
    FutureProvider.autoDispose<Loaded<DisciplinasProfessor>>((ref) {
      ref.watch(identidadeSessaoProvider);
      return ref.watch(professorRepositoryProvider).disciplinas();
    }, retry: _semRepeticao);

/// Pacote de uma disciplina (§3.2), guardado inteiro no aparelho.
final pacoteProvider = FutureProvider.autoDispose
    .family<Loaded<PacoteDisciplina>, int>((ref, disciplinaId) {
      ref.watch(identidadeSessaoProvider);
      return ref.watch(professorRepositoryProvider).pacote(disciplinaId);
    }, retry: _semRepeticao);

/// Boletim da disciplina (§3.5), só leitura.
final resultadosProvider = FutureProvider.autoDispose
    .family<Loaded<ResultadosDisciplina>, int>((ref, disciplinaId) {
      ref.watch(identidadeSessaoProvider);
      return ref.watch(professorRepositoryProvider).resultados(disciplinaId);
    }, retry: _semRepeticao);

/// "Hoje" do aparelho, trocável nos testes.
final hojeProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Uma aula de hoje, com a disciplina a que pertence.
typedef AulaDoDia = ({DisciplinaProfessor disciplina, Aula aula});

/// Meses com chamada incompleta de uma disciplina (do pacote).
typedef PendenciasDaDisciplina = ({
  DisciplinaProfessor disciplina,
  List<PendenciaFrequencia> pendencias,
});

/// Resumo da tela "Hoje", montado a partir dos pacotes.
typedef ResumoDoDia = ({
  List<AulaDoDia> aulas,
  List<PendenciasDaDisciplina> pendencias,
  int falhas,
});

/// Aulas de hoje e pendências de frequência de todas as disciplinas, a partir
/// dos pacotes (cada um também fica guardado para uso offline). Uma
/// disciplina cujo pacote falha fica de fora, sem derrubar as outras;
/// [ResumoDoDia.falhas] conta quantas.
final resumoDoDiaProvider = FutureProvider.autoDispose<ResumoDoDia>((
  ref,
) async {
  final lista = await ref.watch(disciplinasProfessorProvider.future);
  final hoje = ref.watch(hojeProvider)();
  final aulas = <AulaDoDia>[];
  final pendencias = <PendenciasDaDisciplina>[];
  var falhas = 0;
  for (final d in lista.data.disciplinas) {
    try {
      final pacote = (await ref.watch(pacoteProvider(d.id).future)).data;
      for (final a in pacote.aulas) {
        if (a.data.year == hoje.year &&
            a.data.month == hoje.month &&
            a.data.day == hoje.day) {
          aulas.add((disciplina: d, aula: a));
        }
      }
      if (pacote.pendenciasFrequencia.isNotEmpty) {
        pendencias.add((
          disciplina: d,
          pendencias: pacote.pendenciasFrequencia,
        ));
      }
    } on Object {
      falhas++;
    }
  }
  return (aulas: aulas, pendencias: pendencias, falhas: falhas);
}, retry: _semRepeticao);
