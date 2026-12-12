import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../app_providers.dart';
import '../../../data/cache/cached_fetch.dart';
import '../../../data/models/aluno_boletim.dart';
import '../../../data/models/aluno_turma.dart';
import '../../auth/auth_controller.dart';

/// Quem está logado e em qual contexto, sem os tokens: o refresh troca os
/// tokens, mas não a identidade. Muda no logout, na expiração, no login e na
/// troca de contexto. Providers de dado do aluno dependem dele para nunca
/// servir (nem herdar a escolha de) outra sessão.
final identidadeSessaoProvider = Provider<String>(
  (ref) => ref.watch(
    authControllerProvider.select(
      (estado) => switch (estado) {
        Autenticado(:final sessao) =>
          'aluno:${sessao.contextoAtual.instituicaoId}:'
              '${sessao.contextoAtual.perfil.name}',
        PrecisaTrocarSenha() => 'trocar-senha',
        AuthCarregando() => 'carregando',
        NaoAutenticado() => 'fora',
      },
    ),
  ),
);

/// Matrícula escolhida pelo aluno (`alunoTurmaId`); `null` = padrão do
/// servidor (a ativa mais recente). Volta a `null` quando a identidade da
/// sessão muda: o usuário B não herda a escolha do A.
final alunoTurmaSelecionadaProvider = StateProvider<int?>((ref) {
  ref.watch(identidadeSessaoProvider);
  return null;
});

// Sem repetição automática do Riverpod: quem decide repetir é o usuário
// ("Tentar novamente"), e só em erro transitório.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Matrículas do aluno (a seleção por si só não as muda).
final turmasProvider = FutureProvider.autoDispose<Loaded<List<TurmaAluno>>>((
  ref,
) {
  ref.watch(identidadeSessaoProvider);
  return ref.watch(alunoRepositoryProvider).turmas();
}, retry: _semRepeticao);

/// Boletim da matrícula escolhida; refaz a busca quando a escolha muda.
final boletimProvider = FutureProvider.autoDispose<Loaded<Boletim>>((ref) {
  ref.watch(identidadeSessaoProvider);
  final alunoTurmaId = ref.watch(alunoTurmaSelecionadaProvider);
  return ref.watch(alunoRepositoryProvider).boletim(alunoTurmaId: alunoTurmaId);
}, retry: _semRepeticao);
