import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app_providers.dart';
import '../../../data/cache/cached_fetch.dart';
import '../../../data/models/aluno_conteudo.dart';
import '../boletim/boletim_providers.dart';

// Sem repetição automática: quem decide repetir é o usuário.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Conteúdos de uma disciplina do aluno (`alunoDisciplinaId > 0`; a tela não
/// chama com 0).
///
/// Manda o `alunoTurmaId` escolhido, se houver: a disciplina pertence a UMA
/// matrícula e, sem ele, o servidor procura só na padrão (`404` para uma
/// disciplina de matrícula histórica aberta pelo boletim dela).
final conteudosProvider = FutureProvider.autoDispose
    .family<Loaded<List<ConteudoAula>>, int>((ref, alunoDisciplinaId) {
      ref.watch(identidadeSessaoProvider);
      final alunoTurmaId = ref.watch(alunoTurmaSelecionadaProvider);
      return ref
          .watch(alunoRepositoryProvider)
          .conteudos(alunoDisciplinaId, alunoTurmaId: alunoTurmaId);
    }, retry: _semRepeticao);
