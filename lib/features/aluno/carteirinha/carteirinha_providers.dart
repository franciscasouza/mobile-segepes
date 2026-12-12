import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app_providers.dart';
import '../../../data/cache/cached_fetch.dart';
import '../../../data/models/aluno_carteirinha.dart';
import '../boletim/boletim_providers.dart';

// Sem repetição automática: quem decide repetir é o usuário, e só em erro
// transitório.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Relógio da tela (instante "agora"). Existe para os testes controlarem o
/// "vencida"; no app é `DateTime.now`.
final agoraProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Carteirinha da matrícula escolhida (`null` = a ativa mais recente, no
/// servidor).
///
/// ATENÇÃO: a rota pode EMITIR a carteirinha (escreve no servidor). Por isso
/// este provider é `autoDispose` e SÓ a tela da carteirinha o lê: nada da
/// casca, do selo, do seletor ou das abas, e nenhuma pré-carga, pode
/// observá-lo.
final carteirinhaProvider = FutureProvider.autoDispose<Loaded<Carteirinha>>((
  ref,
) {
  ref.watch(identidadeSessaoProvider);
  final alunoTurmaId = ref.watch(alunoTurmaSelecionadaProvider);
  return ref
      .watch(alunoRepositoryProvider)
      .carteirinha(alunoTurmaId: alunoTurmaId);
}, retry: _semRepeticao);

/// Bytes da foto do aluno, só em memória (sem cache em disco). Uma busca por
/// instância da tela: a tela observa este provider enquanto está aberta e não
/// repete em caso de erro (cai no avatar com as iniciais).
final fotoProvider = FutureProvider.autoDispose<Uint8List>((ref) {
  ref.watch(identidadeSessaoProvider);
  return ref.watch(alunoRepositoryProvider).foto();
}, retry: _semRepeticao);
