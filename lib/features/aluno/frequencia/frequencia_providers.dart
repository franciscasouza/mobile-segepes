import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app_providers.dart';
import '../../../data/cache/cached_fetch.dart';
import '../../../data/models/aluno_frequencia.dart';
import '../boletim/boletim_providers.dart';

// Sem repetição automática: quem decide repetir é o usuário.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Frequência da matrícula escolhida; refaz a busca quando a escolha muda.
final frequenciaProvider = FutureProvider.autoDispose<Loaded<Frequencia>>((
  ref,
) {
  ref.watch(identidadeSessaoProvider);
  final alunoTurmaId = ref.watch(alunoTurmaSelecionadaProvider);
  return ref
      .watch(alunoRepositoryProvider)
      .frequencia(alunoTurmaId: alunoTurmaId);
}, retry: _semRepeticao);
