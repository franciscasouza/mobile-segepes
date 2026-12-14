import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../data/fila/motor_da_fila.dart';
import '../../data/fila/operacao.dart';
import '../../data/models/professor.dart';
import 'componentes_professor.dart';
import 'fila_providers.dart';
import 'textos_professor.dart';

/// Tolerância entre a captura e o envio (contrato §4.2; o servidor decide).
const _toleranciaDias = 7;

/// A partir de quantos dias o app avisa do prazo (guia §7).
const _avisoAPartirDeDias = 5;

/// Aba "Envios": o que espera o servidor, o que precisa de decisão do
/// professor (conflitos e recusas) e o aviso de prazo.
class EnviosPage extends ConsumerWidget {
  const EnviosPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(filaProvider);
    final tema = Theme.of(context);
    if (!estado.carregada) {
      return const Center(child: CircularProgressIndicator());
    }
    final aguardando = estado.aguardando.toList();
    final atencao = estado.precisamAtencao.toList();
    final agora = DateTime.now();
    final perto = [
      for (final o in estado.operacoes)
        if (agora.difference(o.capturado.horaEfetiva).inDays >=
            _avisoAPartirDeDias)
          o,
    ];
    return RefreshIndicator(
      onRefresh: () =>
          ref.read(filaProvider.notifier).sincronizar(forcar: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          _Resumo(estado: estado),
          if (perto.isNotEmpty)
            Aviso(
              icone: Icons.timer_outlined,
              tom: Tom.erro,
              titulo: 'Sincronize até ${_prazo(perto)}',
              texto:
                  'Lançamentos com mais de $_toleranciaDias dias não podem '
                  'mais ser enviados pelo app.',
            ),
          if (atencao.isNotEmpty) ...[
            const TituloSecao('Precisa de atenção'),
            for (final o in atencao)
              _CartaoAtencao(key: ValueKey('atencao-${o.operationId}'), op: o),
          ],
          const TituloSecao('Aguardando envio'),
          if (aguardando.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Text(
                'Nada aguardando envio.',
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.outline,
                ),
              ),
            )
          else
            for (final o in aguardando)
              _CartaoAguardando(key: ValueKey('fila-${o.operationId}'), op: o),
        ],
      ),
    );
  }

  static String _prazo(List<OperacaoFila> ops) {
    final mais = ops
        .map((o) => o.capturado.horaEfetiva)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return formatarDataHora(mais.add(const Duration(days: _toleranciaDias)));
  }
}

class _Resumo extends ConsumerWidget {
  const _Resumo({required this.estado});

  final EstadoFila estado;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = estado.aguardando.length;
    final ultimo = estado.ultimoEnvio;
    return ResumoMarca(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n == 0
                ? 'Tudo enviado'
                : (n == 1 ? '1 lançamento na fila' : '$n lançamentos na fila'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            ultimo == null
                ? 'Ainda sem envio nesta abertura do app'
                : 'Último envio em ${formatarDataHora(ultimo)}',
            style: const TextStyle(fontSize: 13, color: Color(0xEBFFFFFF)),
          ),
          const SizedBox(height: 14),
          FilledButton.tonal(
            key: const ValueKey('enviar-agora'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0x33FFFFFF),
              foregroundColor: const Color(0xFFFFFFFF),
              minimumSize: const Size(0, 44),
            ),
            onPressed: estado.sincronizando || n == 0
                ? null
                : () =>
                      ref.read(filaProvider.notifier).sincronizar(forcar: true),
            child: estado.sincronizando
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFFFFFFF),
                    ),
                  )
                : const Text('Enviar agora'),
          ),
        ],
      ),
    );
  }
}

class _CartaoAguardando extends StatelessWidget {
  const _CartaoAguardando({super.key, required this.op});

  final OperacaoFila op;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Cartao(
      child: Row(
        children: [
          IconeQuadrado(_icone(op.tipo), tom: Tom.aviso),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(op.descricao, style: tema.textTheme.titleSmall),
                Text(
                  'Salvo em ${formatarDataHora(op.criadaEm)}',
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
          Etiqueta(
            op.estado == EstadoOperacao.enviando ? 'Enviando' : 'Na fila',
            tom: Tom.aviso,
          ),
        ],
      ),
    );
  }
}

IconData _icone(TipoOperacao t) => switch (t) {
  TipoOperacao.chamada => Icons.fact_check_outlined,
  TipoOperacao.conteudo => Icons.notes_outlined,
  TipoOperacao.nota => Icons.grading_outlined,
};

/// Conflito ou recusa: o motivo e as ações (decidir, descartar).
class _CartaoAtencao extends ConsumerWidget {
  const _CartaoAtencao({super.key, required this.op});

  final OperacaoFila op;

  MotorDaFila? _motor(WidgetRef ref) {
    try {
      return ref.read(filaProvider.notifier).motor;
    } on StateError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final conflito = op.estado == EstadoOperacao.conflito;
    final motivo = op.mensagem?.trim().isNotEmpty == true
        ? op.mensagem!
        : textoDoMotivo(op.codigo);
    return Cartao(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconeQuadrado(_icone(op.tipo), tom: Tom.erro),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(op.descricao, style: tema.textTheme.titleSmall),
                    Text(
                      'Salvo em ${formatarDataHora(op.criadaEm)}',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              Etiqueta(conflito ? 'Conflito' : 'Recusado', tom: Tom.erro),
            ],
          ),
          if (motivo.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(motivo, style: tema.textTheme.bodyMedium),
          ],
          if (conflito && op.tipo != TipoOperacao.conteudo)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Alterado no servidor: ${_nomes(op)}',
                style: tema.textTheme.bodySmall?.copyWith(
                  color: tema.colorScheme.outline,
                ),
              ),
            ),
          if (!conflito && op.itens.isNotEmpty)
            for (final i in op.itens)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${op.rotulos[i.alunoDisciplinaId] ?? 'Aluno'}: '
                  '${i.mensagem ?? textoDoMotivo(i.codigo)}',
                  style: tema.textTheme.bodySmall,
                ),
              ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('descartar-${op.operationId}'),
                  onPressed: () => _descartar(context, ref),
                  child: const Text('Descartar'),
                ),
              ),
              if (conflito) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('decidir-${op.operationId}'),
                    onPressed: () => _decidir(context, ref),
                    child: const Text('Ver e decidir'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  String _nomes(OperacaoFila o) => [
    for (final i in o.itens)
      if (i.conflito) o.rotulos[i.alunoDisciplinaId] ?? 'Aluno',
  ].join(', ');

  Future<void> _descartar(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Descartar este lançamento?'),
        content: const Text(
          'O que você lançou no aparelho não será enviado. Isto não pode ser '
          'desfeito.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _motor(ref)?.descartar(op.operationId);
  }

  Future<void> _decidir(BuildContext context, WidgetRef ref) async {
    final escolha = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Comparacao(op: op),
    );
    final motor = _motor(ref);
    if (escolha == null || motor == null) return;
    if (escolha) {
      await motor.manterOMeu(op.operationId);
      unawaited(ref.read(filaProvider.notifier).sincronizar(forcar: true));
    } else {
      await motor.usarDoServidor(op.operationId);
    }
  }
}

/// Lado a lado: o valor do professor e o atual do servidor. Devolve `true`
/// para "Manter o meu" e `false` para "Usar o do servidor".
class _Comparacao extends StatelessWidget {
  const _Comparacao({required this.op});

  final OperacaoFila op;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Conflito com o servidor', style: tema.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Alguém mudou este lançamento depois que você baixou os dados. '
              'Escolha qual valor vale.',
              style: tema.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Flexible(child: SingleChildScrollView(child: _linhas(context))),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('manter-o-meu'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Manter o meu'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('usar-do-servidor'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Usar o do servidor'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linhas(BuildContext context) {
    switch (op.tipo) {
      case TipoOperacao.conteudo:
        return _Par(
          meu: Text('${op.corpo['conteudo'] ?? '(vazio)'}'),
          servidor: Text('${op.atual?['conteudo'] ?? '(vazio)'}'),
        );
      case TipoOperacao.chamada:
        final meus = {
          for (final a in op.corpo['alunos'] as List<dynamic>)
            ((a as Map)['alunoDisciplinaId'] as num).toInt():
                (a['slots'] as List).map(Slot.deCodigo).toList(),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in op.itens.where((i) => i.conflito))
              _Par(
                titulo: op.rotulos[i.alunoDisciplinaId] ?? 'Aluno',
                meu: Wrap(
                  spacing: 4,
                  children: [
                    for (final s in meus[i.alunoDisciplinaId] ?? const <Slot>[])
                      PilulaSlot(s),
                  ],
                ),
                servidor: Wrap(
                  spacing: 4,
                  children: [
                    for (final s
                        in (i.atual?['slots'] as List<dynamic>? ?? const []))
                      PilulaSlot(Slot.deCodigo(s)),
                  ],
                ),
              ),
          ],
        );
      case TipoOperacao.nota:
        final minhas = {
          for (final it in op.corpo['notas'] as List<dynamic>)
            ((it as Map)['alunoDisciplinaId'] as num).toInt(): it['nota'],
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in op.itens.where((i) => i.conflito))
              _Par(
                titulo: op.rotulos[i.alunoDisciplinaId] ?? 'Aluno',
                meu: Text('${minhas[i.alunoDisciplinaId] ?? '—'}'),
                servidor: Text('${i.atual?['nota'] ?? '—'}'),
              ),
          ],
        );
    }
  }
}

class _Par extends StatelessWidget {
  const _Par({this.titulo, required this.meu, required this.servidor});

  final String? titulo;
  final Widget meu;
  final Widget servidor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final rotulo = tema.textTheme.labelMedium?.copyWith(
      color: tema.colorScheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titulo != null) Text(titulo!, style: tema.textTheme.titleSmall),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('O seu', style: rotulo),
                    const SizedBox(height: 2),
                    meu,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No servidor', style: rotulo),
                    const SizedBox(height: 2),
                    servidor,
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
