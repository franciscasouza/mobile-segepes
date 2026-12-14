import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_providers.dart';
import '../../data/fila/motor_da_fila.dart';
import '../../data/models/sessao.dart';
import '../auth/auth_controller.dart';
import 'professor_providers.dart';

/// Dono da fila: a instituição e a pessoa (CPF mascarado do servidor), para
/// que outro professor no mesmo aparelho nunca envie nem veja a fila de quem
/// saiu. Sem os dados da pessoa (abriu sem conexão), usa o último dono
/// conhecido desta instituição. `null` fora do contexto de professor.
final donoDaFilaProvider = FutureProvider<String?>((ref) async {
  final estado = ref.watch(authControllerProvider);
  if (estado is! Autenticado) return null;
  final c = estado.sessao.contextoAtual;
  if (c.perfil != PerfilApp.professor) return null;
  final store = ref.read(filaStoreProvider);
  final cpf = estado.me?.cpfMascarado.trim() ?? '';
  if (cpf.isNotEmpty) {
    final dono = '${c.instituicaoId}:$cpf';
    try {
      await store.lembrarDono(c.instituicaoId, dono);
    } on Object {
      // Só perde o atalho para a próxima abertura sem conexão.
    }
    return dono;
  }
  try {
    return await store.ultimoDono(c.instituicaoId) ??
        '${c.instituicaoId}:desconhecido';
  } on Object {
    return '${c.instituicaoId}:desconhecido';
  }
});

/// A fila offline do professor, viva enquanto o app está aberto no contexto
/// de professor. Envia sozinha: ao carregar, ao voltar ao primeiro plano, a
/// cada minuto enquanto houver pendentes e logo depois de cada lançamento.
final filaProvider = NotifierProvider<FilaController, EstadoFila>(
  FilaController.new,
);

class FilaController extends Notifier<EstadoFila> {
  MotorDaFila? _motor;

  MotorDaFila get motor {
    final m = _motor;
    if (m == null) throw StateError('Fila ainda não carregada.');
    return m;
  }

  @override
  EstadoFila build() {
    final dono = ref.watch(donoDaFilaProvider).value;
    _motor = null;
    if (dono == null) return const EstadoFila();
    final motor = MotorDaFila(
      store: ref.read(filaStoreProvider),
      relogio: ref.read(relogioCapturaProvider),
      enviar: (operacoes) async {
        final instalacaoId = await ref
            .read(sessionStoreProvider)
            .instalacaoId();
        return ref
            .read(professorApiProvider)
            .sync(instalacaoId: instalacaoId, operacoes: operacoes);
      },
      aoMudar: (e) {
        // Só o motor da sessão atual publica (um antigo pode terminar um
        // envio depois de a sessão mudar).
        if (!identical(_motor, motorAtual)) return;
        try {
          state = e;
        } on Object {
          // Provider já descartado.
        }
      },
      aoTocarDisciplinas: (ids) {
        for (final id in ids) {
          ref.invalidate(pacoteProvider(id));
          ref.invalidate(resultadosProvider(id));
        }
        ref.invalidate(resumoDoDiaProvider);
      },
    );
    motorAtual = motor;
    _motor = motor;
    unawaited(
      motor.carregar(dono).then((_) => sincronizar()).catchError((_) {}),
    );
    final relogio = Timer.periodic(const Duration(minutes: 1), (_) {
      if (motor.estado.aguardando.isNotEmpty) unawaited(sincronizar());
    });
    final ciclo = AppLifecycleListener(
      onResume: () => unawaited(sincronizar()),
    );
    ref.onDispose(() {
      relogio.cancel();
      ciclo.dispose();
      if (identical(motorAtual, motor)) motorAtual = null;
    });
    return const EstadoFila();
  }

  MotorDaFila? motorAtual;

  /// Envia o que estiver pendente. Erros nunca sobem: a fila guarda tudo.
  Future<void> sincronizar({bool forcar = false}) async {
    final m = _motor;
    if (m == null || !m.estado.carregada) return;
    try {
      await m.sincronizar(forcar: forcar);
    } on Object {
      // Nada se perde: os itens continuam na fila.
    }
  }
}
