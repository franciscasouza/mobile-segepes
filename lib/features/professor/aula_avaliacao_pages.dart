import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../data/fila/motor_da_fila.dart';
import '../../data/fila/operacao.dart';
import '../../data/models/professor.dart';
import '../aluno/loaded_async_view.dart';
import 'componentes_professor.dart';
import 'fila_providers.dart';
import 'professor_providers.dart';
import 'textos_professor.dart';

const _salvoNoAparelho =
    'Salvo no aparelho. Será enviado quando houver internet.';

int _idDaRota(GoRouterState s, String nome) =>
    int.tryParse(s.pathParameters[nome] ?? '') ?? 0;

/// Motor da fila já carregado, ou `null` (a tela fica só para leitura).
MotorDaFila? _motor(WidgetRef ref) {
  ref.watch(filaProvider);
  final c = ref.read(filaProvider.notifier);
  final e = ref.read(filaProvider);
  if (!e.carregada) return null;
  try {
    return c.motor;
  } on StateError {
    return null;
  }
}

/// Faixa com o estado do lançamento desta aula/avaliação na fila.
class _EstadoNaFila extends StatelessWidget {
  const _EstadoNaFila(this.op);

  final OperacaoFila? op;

  @override
  Widget build(BuildContext context) {
    final o = op;
    if (o == null) return const SizedBox.shrink();
    return switch (o.estado) {
      EstadoOperacao.pendente || EstadoOperacao.enviando => const Aviso(
        icone: Icons.cloud_upload_outlined,
        tom: Tom.aviso,
        titulo: 'Aguardando envio',
        texto: 'Salvo no aparelho; vai para o servidor quando houver internet.',
      ),
      EstadoOperacao.conflito => const Aviso(
        icone: Icons.call_split,
        tom: Tom.erro,
        titulo: 'Conflito com o servidor',
        texto: 'Alguém mudou este lançamento. Decida em Envios.',
      ),
      EstadoOperacao.recusado => Aviso(
        icone: Icons.block,
        tom: Tom.erro,
        titulo: 'O servidor recusou este lançamento',
        texto: o.mensagem ?? textoDoMotivo(o.codigo),
      ),
    };
  }
}

// ===========================================================================
// Chamada
// ===========================================================================

/// Chamada e conteúdo de uma aula. Com `podeLancar`, o professor marca P/F
/// em cada horário de todos os elegíveis; salva no aparelho e a fila envia.
class AulaPage extends ConsumerWidget {
  const AulaPage({super.key, required this.disciplinaId, required this.aulaId});

  factory AulaPage.daRota(GoRouterState s) => AulaPage(
    disciplinaId: _idDaRota(s, 'id'),
    aulaId: _idDaRota(s, 'aulaId'),
  );

  final int disciplinaId;
  final int aulaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motor = _motor(ref);
    return Scaffold(
      appBar: AppBar(title: const Text('Chamada')),
      body: LoadedAsyncView(
        valor: ref.watch(pacoteProvider(disciplinaId)),
        aoTentarDeNovo: () => ref.invalidate(pacoteProvider(disciplinaId)),
        construir: (p, _) {
          final aula = p.aula(aulaId);
          if (aula == null) {
            return const _NaoEncontrada('Esta aula não está mais no pacote.');
          }
          return _Chamada(
            // Recria o formulário quando o pacote muda (novo download).
            key: ValueKey('chamada-${p.geradoEm.toIso8601String()}'),
            pacote: p,
            aula: aula,
            motor: motor,
          );
        },
      ),
    );
  }
}

class _Chamada extends ConsumerStatefulWidget {
  const _Chamada({
    super.key,
    required this.pacote,
    required this.aula,
    required this.motor,
  });

  final PacoteDisciplina pacote;
  final Aula aula;
  final MotorDaFila? motor;

  @override
  ConsumerState<_Chamada> createState() => _ChamadaState();
}

class _ChamadaState extends ConsumerState<_Chamada> {
  late Map<int, List<Slot>> _slots;
  late final TextEditingController _conteudo;
  bool _alterado = false;
  bool _salvando = false;

  PacoteDisciplina get p => widget.pacote;
  Aula get a => widget.aula;

  bool get _podeChamada => a.chamada.podeLancar && !a.cancelada;

  // O conteúdo não tem `podeLancar` no pacote: aula não cancelada e
  // disciplina sem bloqueio. O servidor revalida (módulo, período).
  bool get _podeConteudo => !a.cancelada && p.bloqueio == null;

  @override
  void initState() {
    super.initState();
    _carregar();
    _conteudo = TextEditingController(
      text: widget.motor?.conteudoExibido(p, a) ?? a.conteudo ?? '',
    );
    _conteudo.addListener(() => setState(() => _alterado = true));
  }

  void _carregar() {
    _slots = {
      for (final id in a.chamada.elegiveis)
        id: List.of(
          widget.motor?.slotsExibidos(p, a, id) ??
              a.chamada.slotsDe(id, a.quantidadeAulas),
        ),
    };
  }

  @override
  void dispose() {
    _conteudo.dispose();
    super.dispose();
  }

  /// Valores que o professor pode escolher no horário [i] do aluno: P e F, e
  /// FJ só onde a base já tinha (o professor não cria falta justificada).
  List<Slot> _opcoes(int alunoId, int i) {
    final base = widget.motor?.baseChamada(p, a, alunoId);
    final temFj = base != null && i < base.length && base[i] == 'fj';
    return [Slot.presente, Slot.falta, if (temFj) Slot.faltaJustificada];
  }

  void _alternar(int alunoId, int i) {
    final atual = _slots[alunoId]![i];
    final opcoes = _opcoes(alunoId, i);
    final j = opcoes.indexOf(atual);
    setState(() {
      _slots[alunoId]![i] = opcoes[(j + 1) % opcoes.length];
      _alterado = true;
    });
  }

  void _todosPresentes() => setState(() {
    for (final s in _slots.values) {
      for (var i = 0; i < s.length; i++) {
        if (s[i] != Slot.faltaJustificada) s[i] = Slot.presente;
      }
    }
    _alterado = true;
  });

  bool get _completa => _slots.values.every((s) => !s.contains(Slot.vazio));

  Future<void> _salvar() async {
    final motor = widget.motor;
    if (motor == null || _salvando) return;
    setState(() => _salvando = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (_podeChamada && _completa) {
        await motor.registrarChamada(p, a, _slots);
      }
      if (_podeConteudo) {
        await motor.registrarConteudo(p, a, _conteudo.text);
      }
      if (!mounted) return;
      setState(() => _alterado = false);
      messenger.showSnackBar(const SnackBar(content: Text(_salvoNoAparelho)));
      unawaited(ref.read(filaProvider.notifier).sincronizar());
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final elegiveis = a.chamada.elegiveis.toSet();
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    final presentes = _slots.values
        .where((s) => s.isNotEmpty && s.every((x) => x == Slot.presente))
        .length;
    final op =
        widget.motor?.ultimaPara(TipoOperacao.chamada, a.id) ??
        widget.motor?.ultimaPara(TipoOperacao.conteudo, a.id);
    final podeSalvar =
        widget.motor != null &&
        _alterado &&
        !_salvando &&
        ((_podeChamada && _completa) || _podeConteudo);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 4, bottom: 24),
            children: [
              Cartao(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.disciplina.nome,
                            style: tema.textTheme.titleSmall,
                          ),
                        ),
                        Etiqueta(
                          rotuloStatusAula(a.status),
                          tom: a.cancelada ? Tom.erro : Tom.neutro,
                        ),
                      ],
                    ),
                    Text(
                      [
                        p.disciplina.turma.nome,
                        formatarData(a.data),
                        a.quantidadeAulas == 1
                            ? '1 aula'
                            : '${a.quantidadeAulas} aulas',
                        if (a.origem != 'Regular') rotuloOrigemAula(a.origem),
                      ].join(' · '),
                      style: sub,
                    ),
                    const SizedBox(height: 12),
                    if (_podeConteudo && widget.motor != null)
                      TextField(
                        key: const ValueKey('campo-conteudo'),
                        controller: _conteudo,
                        maxLength: 4000,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Conteúdo da aula',
                          hintText: 'Ex.: Normalização (1FN a 3FN)',
                          counterText: '',
                        ),
                      )
                    else ...[
                      Text(
                        a.cancelada
                            ? 'Motivo do cancelamento'
                            : 'Conteúdo da aula',
                        style: tema.textTheme.labelMedium?.copyWith(
                          color: tema.colorScheme.outline,
                        ),
                      ),
                      Text(
                        (a.conteudo?.trim() ?? '').isEmpty
                            ? 'Não registrado'
                            : a.conteudo!.trim(),
                        style: tema.textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
              AtualizadoEm(p.geradoEm),
              _EstadoNaFila(op),
              if (!a.chamada.podeLancar)
                Aviso(
                  icone: Icons.lock_outline,
                  tom: Tom.erro,
                  titulo: 'Chamada bloqueada',
                  texto: textoDoMotivo(a.chamada.motivoBloqueio),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ALUNOS · $presentes de ${_slots.length} presentes',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: tema.colorScheme.outline,
                        ),
                      ),
                    ),
                    if (_podeChamada && widget.motor != null)
                      TextButton(
                        key: const ValueKey('todos-presentes'),
                        onPressed: _todosPresentes,
                        child: const Text('Todos presentes'),
                      ),
                  ],
                ),
              ),
              Cartao(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (final al in p.alunos)
                      _LinhaChamada(
                        key: ValueKey('chamada-${al.alunoDisciplinaId}'),
                        aluno: al,
                        elegivel: elegiveis.contains(al.alunoDisciplinaId),
                        slots:
                            _slots[al.alunoDisciplinaId] ??
                            a.chamada.slotsDe(
                              al.alunoDisciplinaId,
                              a.quantidadeAulas,
                            ),
                        aoTocar: _podeChamada && widget.motor != null
                            ? (i) => _alternar(al.alunoDisciplinaId, i)
                            : null,
                      ),
                  ],
                ),
              ),
              if (_podeChamada && !_completa)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    'Marque todos os horários de todos os alunos para salvar '
                    'a chamada.',
                    style: sub,
                  ),
                ),
            ],
          ),
        ),
        if ((_podeChamada || _podeConteudo) && widget.motor != null)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                key: const ValueKey('salvar-chamada'),
                onPressed: podeSalvar ? _salvar : null,
                child: Text(
                  _podeChamada ? 'Salvar chamada' : 'Salvar conteúdo',
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LinhaChamada extends StatelessWidget {
  const _LinhaChamada({
    super.key,
    required this.aluno,
    required this.elegivel,
    required this.slots,
    required this.aoTocar,
  });

  final AlunoDiario aluno;
  final bool elegivel;
  final List<Slot> slots;
  final void Function(int horario)? aoTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Opacity(
      opacity: elegivel ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AvatarAluno(aluno.nome, apagado: !elegivel),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aluno.nome, style: tema.textTheme.titleSmall),
                  if (!elegivel)
                    Text(
                      'Não elegível nesta data',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    ),
                ],
              ),
            ),
            if (elegivel)
              Wrap(
                spacing: 4,
                children: [
                  for (var i = 0; i < slots.length; i++)
                    aoTocar == null
                        ? PilulaSlot(slots[i])
                        : InkWell(
                            key: ValueKey('slot-${aluno.alunoDisciplinaId}-$i'),
                            borderRadius: const BorderRadius.all(
                              Radius.circular(8),
                            ),
                            onTap: () => aoTocar!(i),
                            child: PilulaSlot(slots[i]),
                          ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Notas
// ===========================================================================

/// Notas de uma avaliação. Com `podeLancar`, o professor digita a nota
/// inteira de cada elegível (0 a `valor`); salva no aparelho e a fila envia.
class AvaliacaoPage extends ConsumerWidget {
  const AvaliacaoPage({
    super.key,
    required this.disciplinaId,
    required this.avaliacaoId,
  });

  factory AvaliacaoPage.daRota(GoRouterState s) => AvaliacaoPage(
    disciplinaId: _idDaRota(s, 'id'),
    avaliacaoId: _idDaRota(s, 'avaliacaoId'),
  );

  final int disciplinaId;
  final int avaliacaoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motor = _motor(ref);
    return Scaffold(
      appBar: AppBar(title: const Text('Notas')),
      body: LoadedAsyncView(
        valor: ref.watch(pacoteProvider(disciplinaId)),
        aoTentarDeNovo: () => ref.invalidate(pacoteProvider(disciplinaId)),
        construir: (p, _) {
          final a = p.avaliacao(avaliacaoId);
          if (a == null) {
            return const _NaoEncontrada(
              'Esta avaliação não está mais no pacote.',
            );
          }
          return _Notas(
            key: ValueKey('notas-${p.geradoEm.toIso8601String()}'),
            pacote: p,
            avaliacao: a,
            motor: motor,
          );
        },
      ),
    );
  }
}

class _Notas extends ConsumerStatefulWidget {
  const _Notas({
    super.key,
    required this.pacote,
    required this.avaliacao,
    required this.motor,
  });

  final PacoteDisciplina pacote;
  final Avaliacao avaliacao;
  final MotorDaFila? motor;

  @override
  ConsumerState<_Notas> createState() => _NotasState();
}

class _NotasState extends ConsumerState<_Notas> {
  final Map<int, TextEditingController> _campos = {};
  bool _alterado = false;
  bool _salvando = false;

  Avaliacao get av => widget.avaliacao;
  bool get _pode => av.podeLancar && widget.motor != null;

  /// Maior nota possível: inteira, até o `valor` da avaliação.
  int? get _maximo => av.valor?.floor();

  @override
  void initState() {
    super.initState();
    for (final id in av.elegiveis) {
      final n =
          widget.motor?.notaExibida(widget.pacote, av, id) ??
          av.notaDe(id)?.nota;
      final c = TextEditingController(text: n?.toString() ?? '');
      c.addListener(() => setState(() => _alterado = true));
      _campos[id] = c;
    }
  }

  @override
  void dispose() {
    for (final c in _campos.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _erroDe(int id) {
    final t = _campos[id]?.text.trim() ?? '';
    if (t.isEmpty) return null;
    final n = int.tryParse(t);
    final max = _maximo;
    if (n == null || n < 0 || (max != null && n > max)) {
      return max == null ? 'Nota inválida' : 'De 0 a $max';
    }
    return null;
  }

  bool get _temErro => _campos.keys.any((id) => _erroDe(id) != null);

  Future<void> _salvar() async {
    final motor = widget.motor;
    if (motor == null || _salvando || _temErro) return;
    setState(() => _salvando = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Campo vazio = sem lançamento novo (nenhuma rota apaga nota).
      final notas = <int, int>{};
      for (final e in _campos.entries) {
        final n = int.tryParse(e.value.text.trim());
        if (n != null) notas[e.key] = n;
      }
      await motor.registrarNotas(widget.pacote, av, notas);
      if (!mounted) return;
      setState(() => _alterado = false);
      messenger.showSnackBar(const SnackBar(content: Text(_salvoNoAparelho)));
      unawaited(ref.read(filaProvider.notifier).sincronizar());
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final p = widget.pacote;
    final elegiveis = av.elegiveis.toSet();
    final sub = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.outline,
    );
    String? etapa;
    for (final e in p.etapas) {
      if (e.id == av.etapaId) etapa = e.nome;
    }
    final preenchidas = _campos.values
        .where((c) => c.text.trim().isNotEmpty)
        .length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 4, bottom: 24),
            children: [
              Cartao(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(av.titulo, style: tema.textTheme.titleMedium),
                    Text(
                      [
                        p.disciplina.nome,
                        ?etapa,
                        if (av.data != null) formatarData(av.data!),
                      ].join(' · '),
                      style: sub,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (av.tipo.isNotEmpty) Etiqueta(av.tipo),
                        Etiqueta(
                          'Nota de 0 a ${formatarNumero(av.valor)}',
                          tom: Tom.info,
                        ),
                        if (av.recuperacao)
                          const Etiqueta('Recuperação', tom: Tom.aviso),
                      ],
                    ),
                    if ((av.descricao ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(av.descricao!, style: tema.textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
              AtualizadoEm(p.geradoEm),
              _EstadoNaFila(widget.motor?.ultimaPara(TipoOperacao.nota, av.id)),
              if (!av.podeLancar)
                Aviso(
                  icone: Icons.lock_outline,
                  tom: Tom.erro,
                  titulo: 'Lançamento bloqueado',
                  texto: textoDoMotivo(av.motivoBloqueio),
                ),
              TituloSecao(
                'Alunos · $preenchidas de ${elegiveis.length} com nota',
              ),
              Cartao(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (final al in p.alunos)
                      _LinhaNota(
                        key: ValueKey('nota-${al.alunoDisciplinaId}'),
                        aluno: al,
                        elegivel: elegiveis.contains(al.alunoDisciplinaId),
                        nota: av.notaDe(al.alunoDisciplinaId),
                        campo: _pode ? _campos[al.alunoDisciplinaId] : null,
                        erro: _erroDe(al.alunoDisciplinaId),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_pode)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                key: const ValueKey('salvar-notas'),
                onPressed: _alterado && !_salvando && !_temErro
                    ? _salvar
                    : null,
                child: const Text('Salvar notas'),
              ),
            ),
          ),
      ],
    );
  }
}

class _LinhaNota extends StatelessWidget {
  const _LinhaNota({
    super.key,
    required this.aluno,
    required this.elegivel,
    required this.nota,
    required this.campo,
    required this.erro,
  });

  final AlunoDiario aluno;
  final bool elegivel;
  final NotaLancada? nota;
  final TextEditingController? campo;
  final String? erro;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final obs = nota?.observacao?.trim() ?? '';
    final c = campo;
    return Opacity(
      opacity: elegivel ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            AvatarAluno(aluno.nome, apagado: !elegivel),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aluno.nome, style: tema.textTheme.titleSmall),
                  if (!elegivel)
                    Text(
                      'Não elegível',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    )
                  else if (erro != null)
                    Text(
                      erro!,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.error,
                      ),
                    )
                  else if (obs.isNotEmpty)
                    Text(
                      obs,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.outline,
                      ),
                    ),
                ],
              ),
            ),
            if (elegivel && c != null)
              SizedBox(
                width: 72,
                child: TextField(
                  key: ValueKey('campo-nota-${aluno.alunoDisciplinaId}'),
                  controller: c,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: tema.textTheme.titleMedium,
                  decoration: InputDecoration(
                    hintText: '—',
                    isDense: true,
                    errorText: erro == null ? null : '',
                    errorStyle: const TextStyle(height: 0, fontSize: 0),
                  ),
                ),
              )
            else
              // Sem lançamento = "—", nunca 0.
              Text(
                nota?.nota == null ? '—' : '${nota!.nota}',
                style: tema.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: nota?.nota == null ? tema.colorScheme.outline : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NaoEncontrada extends StatelessWidget {
  const _NaoEncontrada(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(texto, textAlign: TextAlign.center),
    ),
  );
}
