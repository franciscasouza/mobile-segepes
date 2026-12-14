// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exception.dart';
import '../models/professor.dart';
import 'fila_store.dart';
import 'operacao.dart';
import 'relogio_captura.dart';

/// Quantas operações vão por lote, no máximo (guia §4, item 2: até o HML
/// medir, 25, mesmo que o pacote permita 100).
const maxOperacoesPorLote = 25;

/// Corpo máximo de um lote, se o pacote não disser outro.
const maxBytesPadrao = 524288;

/// Recuo entre tentativas depois de falha transitória (guia §4 e §5).
const _recuos = [
  Duration(seconds: 10),
  Duration(seconds: 30),
  Duration(minutes: 1),
  Duration(minutes: 5),
];

/// Retrato da fila para a interface.
@immutable
class EstadoFila {
  const EstadoFila({
    this.dono,
    this.operacoes = const [],
    this.confirmados = const {},
    this.sincronizando = false,
    this.ultimoEnvio,
    this.proximaTentativa,
    this.carregada = false,
  });

  final String? dono;
  final List<OperacaoFila> operacoes;
  final Map<String, dynamic> confirmados;
  final bool sincronizando;
  final DateTime? ultimoEnvio;
  final DateTime? proximaTentativa;
  final bool carregada;

  Iterable<OperacaoFila> get aguardando => operacoes.where(
    (o) =>
        o.estado == EstadoOperacao.pendente ||
        o.estado == EstadoOperacao.enviando,
  );

  Iterable<OperacaoFila> get precisamAtencao =>
      operacoes.where((o) => o.precisaAtencao);

  /// Itens que ainda vão (ou podem ir) ao servidor: os pendentes e os que
  /// esperam decisão. Conta para o selo da aba.
  int get totalNaoEnviado => operacoes.length;

  EstadoFila copyWith({
    String? dono,
    List<OperacaoFila>? operacoes,
    Map<String, dynamic>? confirmados,
    bool? sincronizando,
    DateTime? ultimoEnvio,
    DateTime? proximaTentativa,
    bool limparProximaTentativa = false,
    bool? carregada,
  }) => EstadoFila(
    dono: dono ?? this.dono,
    operacoes: operacoes ?? this.operacoes,
    confirmados: confirmados ?? this.confirmados,
    sincronizando: sincronizando ?? this.sincronizando,
    ultimoEnvio: ultimoEnvio ?? this.ultimoEnvio,
    proximaTentativa: limparProximaTentativa
        ? null
        : (proximaTentativa ?? this.proximaTentativa),
    carregada: carregada ?? this.carregada,
  );
}

/// Envia um lote e devolve o `data` da resposta `200`, ou lança
/// [AppException].
typedef EnviarLote = Future<Object?> Function(
  List<Map<String, Object?>> operacoes,
);

/// A fila offline do professor, sem Riverpod nem interface: monta as
/// operações (chamada, conteúdo, nota), guarda, envia em lotes e aplica cada
/// resultado do servidor (guia da API do professor, §3 a §6).
///
/// Regras que valem aqui:
/// - nada sai da fila em silêncio: só `aceito`/`ja_aplicado` ou uma decisão
///   do professor tiram um item;
/// - tempo esgotado, rede e `5xx` = resultado desconhecido: o item volta a
///   pendente e é reenviado com o MESMO `operationId`;
/// - um envio por vez.
class MotorDaFila {
  MotorDaFila({
    required FilaStore store,
    required RelogioCaptura relogio,
    required EnviarLote enviar,
    required this.aoMudar,
    this.aoTocarDisciplinas,
    DateTime Function() agora = DateTime.now,
    String Function()? novoId,
  }) : _store = store,
       _relogio = relogio,
       _enviar = enviar,
       _agora = agora,
       _novoId = novoId ?? (() => const Uuid().v4());

  final FilaStore _store;
  final RelogioCaptura _relogio;
  final EnviarLote _enviar;
  final DateTime Function() _agora;
  final String Function() _novoId;

  /// Chamado a cada mudança de estado.
  final void Function(EstadoFila) aoMudar;

  /// Disciplinas cujo pacote deve ser baixado de novo (guia §8).
  final void Function(Set<int> disciplinas)? aoTocarDisciplinas;

  EstadoFila _estado = const EstadoFila();
  EstadoFila get estado => _estado;
  int _falhasSeguidas = 0;

  // Uma gravação por vez: a fila é lida, alterada e regravada inteira.
  Future<void> _trava = Future<void>.value();

  Future<T> _exclusivo<T>(Future<T> Function() f) {
    final r = _trava.then((_) => f());
    _trava = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  void _publicar(EstadoFila e) {
    _estado = e;
    aoMudar(e);
  }

  /// Carrega a fila de [dono]. Itens que ficaram `enviando` (o app fechou no
  /// meio do envio) voltam a pendente: o reenvio é seguro.
  Future<void> carregar(String dono) => _exclusivo(() async {
    final lidas = await _store.ler(dono);
    final confirmados = await _store.lerConfirmados(dono);
    _publicar(
      EstadoFila(
        dono: dono,
        operacoes: [
          for (final o in lidas)
            o.estado == EstadoOperacao.enviando
                ? o.copyWith(estado: EstadoOperacao.pendente)
                : o,
        ],
        confirmados: confirmados,
        carregada: true,
      ),
    );
  });

  Future<void> _gravar(
    List<OperacaoFila> ops, {
    Map<String, dynamic>? conf,
  }) async {
    final dono = _estado.dono;
    if (dono == null) throw StateError('Fila sem dono carregado.');
    await _store.gravar(dono, ops);
    if (conf != null) await _store.gravarConfirmados(dono, conf);
    _publicar(_estado.copyWith(operacoes: ops, confirmados: conf));
  }

  // ---------------------------------------------------------------------
  // Valores exibidos e bases
  // ---------------------------------------------------------------------

  /// Valor confirmado pelo servidor depois do pacote [geradoEm], se houver.
  Map<String, dynamic>? _confirmadoDepois(String chave, DateTime geradoEm) {
    final c = _estado.confirmados[chave] as Map<String, dynamic>?;
    if (c == null) return null;
    final em = DateTime.tryParse(c['em'] as String? ?? '');
    if (em == null || !em.isAfter(geradoEm)) return null;
    return c;
  }

  /// Slots-base do aluno: o confirmado mais novo que o pacote, senão o do
  /// pacote (`null` = sem registro).
  List<String>? baseChamada(PacoteDisciplina p, Aula a, int alunoId) {
    final c = _confirmadoDepois('chamada:${a.id}', p.geradoEm);
    final doConfirmado = (c?['alunos'] as Map<String, dynamic>?)?['$alunoId'];
    if (doConfirmado != null) return List<String>.from(doConfirmado as List);
    for (final r in a.chamada.registros) {
      if (r.alunoDisciplinaId == alunoId) {
        return [for (final s in r.slots) s.codigo];
      }
    }
    return null;
  }

  String? baseConteudo(PacoteDisciplina p, Aula a) {
    final c = _confirmadoDepois('conteudo:${a.id}', p.geradoEm);
    if (c != null) return c['conteudo'] as String?;
    return _normalizarConteudo(a.conteudo);
  }

  ({int? nota, String? observacao}) baseNota(
    PacoteDisciplina p,
    Avaliacao av,
    int alunoId,
  ) {
    final c = _confirmadoDepois('nota:${av.id}', p.geradoEm);
    final item = (c?['notas'] as Map<String, dynamic>?)?['$alunoId'];
    if (item is Map) {
      return (
        nota: (item['nota'] as num?)?.toInt(),
        observacao: item['observacao'] as String?,
      );
    }
    final n = av.notaDe(alunoId);
    return (nota: n?.nota, observacao: n?.observacao);
  }

  /// A operação mais recente da fila para [tipo] e [alvoId], se houver.
  OperacaoFila? ultimaPara(TipoOperacao tipo, int alvoId) {
    OperacaoFila? achada;
    for (final o in _estado.operacoes) {
      if (o.tipo == tipo && o.alvoId == alvoId) achada = o;
    }
    return achada;
  }

  /// Slots que a tela mostra: o da fila (ainda não confirmado) ou a base.
  List<Slot> slotsExibidos(PacoteDisciplina p, Aula a, int alunoId) {
    for (final o in _estado.operacoes.reversed) {
      if (o.tipo != TipoOperacao.chamada || o.alvoId != a.id) continue;
      for (final al in (o.corpo['alunos'] as List<dynamic>)) {
        final m = al as Map<String, dynamic>;
        if ((m['alunoDisciplinaId'] as num).toInt() == alunoId) {
          return [for (final s in m['slots'] as List) Slot.deCodigo(s)];
        }
      }
    }
    final base = baseChamada(p, a, alunoId);
    if (base == null) return List.filled(a.quantidadeAulas, Slot.vazio);
    return [for (final s in base) Slot.deCodigo(s)];
  }

  String? conteudoExibido(PacoteDisciplina p, Aula a) {
    final o = ultimaPara(TipoOperacao.conteudo, a.id);
    if (o != null) return o.corpo['conteudo'] as String?;
    return baseConteudo(p, a);
  }

  int? notaExibida(PacoteDisciplina p, Avaliacao av, int alunoId) {
    for (final o in _estado.operacoes.reversed) {
      if (o.tipo != TipoOperacao.nota || o.alvoId != av.id) continue;
      for (final it in (o.corpo['notas'] as List<dynamic>)) {
        final m = it as Map<String, dynamic>;
        if ((m['alunoDisciplinaId'] as num).toInt() == alunoId) {
          return (m['nota'] as num?)?.toInt();
        }
      }
    }
    return baseNota(p, av, alunoId).nota;
  }

  // ---------------------------------------------------------------------
  // Registrar lançamentos
  // ---------------------------------------------------------------------

  static String? _normalizarConteudo(String? t) {
    final s = t?.trim() ?? '';
    return s.isEmpty ? null : s;
  }

  String _dataCurta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  /// Grava a chamada da aula: TODOS os elegíveis, cada um com
  /// `quantidadeAulas` slots em `p`/`f` (ou `fj` onde a base já tinha).
  /// Substitui a chamada da mesma aula que ainda não foi enviada.
  Future<OperacaoFila> registrarChamada(
    PacoteDisciplina p,
    Aula a,
    Map<int, List<Slot>> slots,
  ) async {
    final capturado = await _relogio.capturar();
    return _exclusivo(() async {
      final alunos = <Map<String, Object?>>[];
      final rotulos = <int, String>{};
      for (final id in a.chamada.elegiveis) {
        final s = slots[id];
        if (s == null ||
            s.length != a.quantidadeAulas ||
            s.contains(Slot.vazio)) {
          throw ArgumentError(
            'Chamada incompleta: todos os elegíveis, todos os horários.',
          );
        }
        final base = baseChamada(p, a, id);
        for (var i = 0; i < s.length; i++) {
          if (s[i] == Slot.faltaJustificada &&
              (base == null || i >= base.length || base[i] != 'fj')) {
            throw ArgumentError('O professor não cria falta justificada.');
          }
        }
        alunos.add({
          'alunoDisciplinaId': id,
          'slots': [for (final x in s) x.codigo],
          'base': base,
        });
        rotulos[id] = p.aluno(id)?.nome ?? '';
      }
      final op = OperacaoFila(
        operationId: _novoId(),
        tipo: TipoOperacao.chamada,
        disciplinaId: p.disciplina.id,
        alvoId: a.id,
        descricao: 'Chamada · ${p.disciplina.nome} · ${_dataCurta(a.data)}',
        criadaEm: _agora(),
        capturado: capturado,
        corpo: {'alunos': alunos},
        rotulos: rotulos,
      );
      final ops = [
        for (final o in _estado.operacoes)
          if (!(o.tipo == TipoOperacao.chamada &&
              o.alvoId == a.id &&
              o.estado == EstadoOperacao.pendente))
            o,
        op,
      ];
      await _gravar(ops);
      return op;
    });
  }

  /// Grava o conteúdo da aula (`null` ou vazio limpa). Não faz nada se o
  /// valor já é o da base e não há nada pendente.
  Future<OperacaoFila?> registrarConteudo(
    PacoteDisciplina p,
    Aula a,
    String? texto,
  ) async {
    if (a.cancelada) {
      throw ArgumentError('Aula cancelada: o campo guarda o motivo.');
    }
    final novo = _normalizarConteudo(texto);
    if (novo != null && novo.length > 4000) {
      throw ArgumentError('Conteúdo acima de 4000 caracteres.');
    }
    final base = baseConteudo(p, a);
    final pendente = _estado.operacoes.any(
      (o) =>
          o.tipo == TipoOperacao.conteudo &&
          o.alvoId == a.id &&
          o.estado == EstadoOperacao.pendente,
    );
    if (novo == base && !pendente) return null;
    final capturado = await _relogio.capturar();
    return _exclusivo(() async {
      final op = OperacaoFila(
        operationId: _novoId(),
        tipo: TipoOperacao.conteudo,
        disciplinaId: p.disciplina.id,
        alvoId: a.id,
        descricao: 'Conteúdo · ${p.disciplina.nome} · ${_dataCurta(a.data)}',
        criadaEm: _agora(),
        capturado: capturado,
        corpo: {
          'conteudo': novo,
          'base': {'conteudo': base},
        },
      );
      final ops = [
        for (final o in _estado.operacoes)
          if (!(o.tipo == TipoOperacao.conteudo &&
              o.alvoId == a.id &&
              o.estado == EstadoOperacao.pendente))
            o,
        op,
      ];
      await _gravar(ops);
      return op;
    });
  }

  /// Grava notas inteiras (0 a `valor`) dos alunos em [notas]; quem não
  /// mudou em relação à base fica de fora. Junta com as notas da mesma
  /// avaliação que ainda não foram enviadas. A observação gravada é mantida.
  Future<OperacaoFila?> registrarNotas(
    PacoteDisciplina p,
    Avaliacao av,
    Map<int, int> notas,
  ) async {
    final maximo = av.valor;
    final capturado = await _relogio.capturar();
    return _exclusivo(() async {
      final pendente = _estado.operacoes.where(
        (o) =>
            o.tipo == TipoOperacao.nota &&
            o.alvoId == av.id &&
            o.estado == EstadoOperacao.pendente,
      );
      final itens = <int, Map<String, Object?>>{};
      final rotulos = <int, String>{};
      for (final o in pendente) {
        for (final it in o.corpo['notas'] as List<dynamic>) {
          final m = Map<String, Object?>.from(it as Map);
          final id = (m['alunoDisciplinaId'] as num).toInt();
          itens[id] = m;
          rotulos[id] = o.rotulos[id] ?? '';
        }
      }
      for (final e in notas.entries) {
        final nota = e.value;
        if (nota < 0 || (maximo != null && nota > maximo)) {
          throw ArgumentError('Nota fora da faixa.');
        }
        final base = baseNota(p, av, e.key);
        if (base.nota == nota) {
          itens.remove(e.key);
          continue;
        }
        itens[e.key] = {
          'alunoDisciplinaId': e.key,
          'nota': nota,
          'observacao': base.observacao,
          'base': {'nota': base.nota, 'observacao': base.observacao},
        };
        rotulos[e.key] = p.aluno(e.key)?.nome ?? '';
      }
      final restantes = [
        for (final o in _estado.operacoes)
          if (!(o.tipo == TipoOperacao.nota &&
              o.alvoId == av.id &&
              o.estado == EstadoOperacao.pendente))
            o,
      ];
      if (itens.isEmpty) {
        await _gravar(restantes);
        return null;
      }
      final op = OperacaoFila(
        operationId: _novoId(),
        tipo: TipoOperacao.nota,
        disciplinaId: p.disciplina.id,
        alvoId: av.id,
        descricao: 'Notas · ${av.titulo} · ${p.disciplina.nome}',
        criadaEm: _agora(),
        capturado: capturado,
        corpo: {'notas': itens.values.toList()},
        rotulos: rotulos,
      );
      await _gravar([...restantes, op]);
      return op;
    });
  }

  // ---------------------------------------------------------------------
  // Decisões do professor
  // ---------------------------------------------------------------------

  /// Descarta a operação inteira ou, numa nota, só o item do aluno.
  Future<void> descartar(String operationId, {int? alunoId}) =>
      _exclusivo(() async {
        final alvo = _achar(operationId);
        final ops = <OperacaoFila>[];
        for (final o in _estado.operacoes) {
          if (o.operationId != operationId) {
            ops.add(o);
          } else if (alunoId != null && o.tipo == TipoOperacao.nota) {
            final semItem = _semAluno(o, alunoId);
            if (semItem != null) ops.add(semItem);
          }
        }
        await _gravar(ops);
        if (alvo != null) aoTocarDisciplinas?.call({alvo.disciplinaId});
      });

  /// "Usar o do servidor": descarta o meu valor; o pacote novo traz o atual.
  Future<void> usarDoServidor(String operationId, {int? alunoId}) async {
    final o = _achar(operationId);
    if (o == null) return;
    await descartar(operationId, alunoId: alunoId);
  }

  /// "Manter o meu": operação NOVA, mesmo valor, `base` = o `atual` do
  /// servidor (guia §6).
  Future<void> manterOMeu(String operationId, {int? alunoId}) async {
    final o = _achar(operationId);
    if (o == null) return;
    final capturado = await _relogio.capturar();
    await _exclusivo(() async {
      final antiga = _achar(operationId);
      if (antiga == null) return;
      final atualPorAluno = {
        for (final i in antiga.itens)
          if (i.conflito) i.alunoDisciplinaId: i.atual,
      };
      Map<String, dynamic> corpo;
      OperacaoFila? sobra;
      switch (antiga.tipo) {
        case TipoOperacao.chamada:
          corpo = {
            'alunos': [
              for (final a in antiga.corpo['alunos'] as List<dynamic>)
                () {
                  final m = Map<String, Object?>.from(a as Map);
                  final id = (m['alunoDisciplinaId'] as num).toInt();
                  if (atualPorAluno.containsKey(id)) {
                    m['base'] = atualPorAluno[id]?['slots'];
                  }
                  return m;
                }(),
            ],
          };
        case TipoOperacao.conteudo:
          corpo = {
            'conteudo': antiga.corpo['conteudo'],
            'base': {'conteudo': antiga.atual?['conteudo']},
          };
        case TipoOperacao.nota:
          final ids = alunoId == null ? atualPorAluno.keys.toSet() : {alunoId};
          corpo = {
            'notas': [
              for (final it in antiga.corpo['notas'] as List<dynamic>)
                if (ids.contains(
                  ((it as Map)['alunoDisciplinaId'] as num).toInt(),
                ))
                  () {
                    final m = Map<String, Object?>.from(it);
                    final id = (m['alunoDisciplinaId'] as num).toInt();
                    final atual = atualPorAluno[id];
                    m['base'] = {
                      'nota': atual?['nota'],
                      'observacao': atual?['observacao'],
                    };
                    return m;
                  }(),
            ],
          };
          sobra = antiga;
          for (final id in ids) {
            sobra = sobra == null ? null : _semAluno(sobra, id);
          }
      }
      final nova = OperacaoFila(
        operationId: _novoId(),
        tipo: antiga.tipo,
        disciplinaId: antiga.disciplinaId,
        alvoId: antiga.alvoId,
        descricao: antiga.descricao,
        criadaEm: _agora(),
        capturado: capturado,
        corpo: corpo,
        rotulos: antiga.rotulos,
      );
      final ops = <OperacaoFila>[
        for (final x in _estado.operacoes)
          if (x.operationId != operationId) x else ?sobra,
        nova,
      ];
      await _gravar(ops);
    });
  }

  OperacaoFila? _achar(String id) {
    for (final o in _estado.operacoes) {
      if (o.operationId == id) return o;
    }
    return null;
  }

  /// A operação de nota sem o aluno (no corpo e nos itens); `null` se não
  /// sobra nenhum.
  OperacaoFila? _semAluno(OperacaoFila o, int alunoId) {
    final notas = [
      for (final it in o.corpo['notas'] as List<dynamic>)
        if (((it as Map)['alunoDisciplinaId'] as num).toInt() != alunoId) it,
    ];
    if (notas.isEmpty) return null;
    final itens = [
      for (final i in o.itens)
        if (i.alunoDisciplinaId != alunoId) i,
    ];
    return o.copyWith(
      corpo: {'notas': notas},
      itens: itens,
      estado: itens.isEmpty ? EstadoOperacao.pendente : o.estado,
    );
  }

  // ---------------------------------------------------------------------
  // Envio
  // ---------------------------------------------------------------------

  bool _enviando = false;

  /// Envia os pendentes em lotes, um de cada vez. [forcar] ignora o recuo
  /// ("Enviar agora").
  Future<void> sincronizar({bool forcar = false}) async {
    if (_enviando || _estado.dono == null) return;
    final proxima = _estado.proximaTentativa;
    if (!forcar && proxima != null && _agora().isBefore(proxima)) return;
    _enviando = true;
    _publicar(_estado.copyWith(sincronizando: true));
    final tocadas = <int>{};
    final jaTentadas = <String>{};
    var tamanhoDoLote = maxOperacoesPorLote;
    try {
      while (true) {
        final lote = await _exclusivo(() async {
          final candidatos = [
            for (final o in _estado.operacoes)
              if (o.estado == EstadoOperacao.pendente &&
                  !jaTentadas.contains(o.operationId))
                o,
          ];
          final escolhidos = <OperacaoFila>[];
          var bytes = 64;
          for (final o in candidatos) {
            final tamanho = utf8.encode(jsonEncode(o.paraEnvio())).length + 1;
            if (escolhidos.length >= tamanhoDoLote) break;
            if (escolhidos.isNotEmpty && bytes + tamanho > maxBytesPadrao) {
              break;
            }
            escolhidos.add(o);
            bytes += tamanho;
          }
          if (escolhidos.isEmpty) return const <OperacaoFila>[];
          final ids = {for (final o in escolhidos) o.operationId};
          await _gravar([
            for (final o in _estado.operacoes)
              ids.contains(o.operationId)
                  ? o.copyWith(estado: EstadoOperacao.enviando)
                  : o,
          ]);
          return escolhidos;
        });
        if (lote.isEmpty) break;

        final Object? resposta;
        try {
          resposta = await _enviar([for (final o in lote) o.paraEnvio()]);
        } on AppException catch (e) {
          if (e.code == AppErrorCode.requisicaoInvalida) {
            if (lote.length > 1) {
              // Lote malformado: um item de cada vez para achar o culpado.
              await _voltarAPendente(lote);
              tamanhoDoLote = 1;
              continue;
            }
            await _recusarPorBug(lote.single);
            jaTentadas.add(lote.single.operationId);
            tocadas.add(lote.single.disciplinaId);
            continue;
          }
          // Rede, tempo esgotado, 5xx, 429, manutenção, sessão: resultado
          // desconhecido. Nada é descartado; os mesmos operationId voltam.
          await _voltarAPendente(lote);
          _agendarRecuo(
            e.code == AppErrorCode.muitasRequisicoes
                ? const Duration(seconds: 30)
                : null,
          );
          return;
        }
        _falhasSeguidas = 0;
        await _aplicar(lote, resposta, tocadas);
        jaTentadas.addAll(lote.map((o) => o.operationId));
        _publicar(
          _estado.copyWith(ultimoEnvio: _agora(), limparProximaTentativa: true),
        );
      }
    } finally {
      _enviando = false;
      _publicar(_estado.copyWith(sincronizando: false));
      if (tocadas.isNotEmpty) aoTocarDisciplinas?.call(tocadas);
    }
  }

  void _agendarRecuo([Duration? minimo]) {
    final i = _falhasSeguidas.clamp(0, _recuos.length - 1);
    _falhasSeguidas++;
    var espera = _recuos[i];
    if (minimo != null && minimo > espera) espera = minimo;
    _publicar(_estado.copyWith(proximaTentativa: _agora().add(espera)));
  }

  Future<void> _voltarAPendente(List<OperacaoFila> lote) => _exclusivo(() {
    final ids = {for (final o in lote) o.operationId};
    return _gravar([
      for (final o in _estado.operacoes)
        ids.contains(o.operationId) && o.estado == EstadoOperacao.enviando
            ? o.copyWith(estado: EstadoOperacao.pendente)
            : o,
    ]);
  });

  Future<void> _recusarPorBug(OperacaoFila op) => _exclusivo(
    () => _gravar([
      for (final o in _estado.operacoes)
        o.operationId == op.operationId
            ? o.copyWith(
                estado: EstadoOperacao.recusado,
                codigo: 'REQUISICAO_INVALIDA',
              )
            : o,
    ]),
  );

  Future<void> _aplicar(
    List<OperacaoFila> lote,
    Object? resposta,
    Set<int> tocadas,
  ) => _exclusivo(() async {
    final dados = resposta is Map<String, dynamic>
        ? resposta
        : const <String, dynamic>{};
    final recebidoEm = DateTime.tryParse(dados['recebidoEm'] as String? ?? '');
    if (recebidoEm != null) {
      unawaited(_relogio.registrarHoraDoServidor(recebidoEm));
    }
    final resultados = (dados['resultados'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final porId = {
      for (final r in resultados) r['operationId'] as String? ?? '': r,
    };
    final conf = Map<String, dynamic>.from(_estado.confirmados);
    final em = (recebidoEm ?? _agora()).toUtc().toIso8601String();
    final novas = <OperacaoFila>[];
    var houveErroTransitorio = false;
    final idsDoLote = {for (final o in lote) o.operationId};

    for (final o in _estado.operacoes) {
      if (!idsDoLote.contains(o.operationId)) {
        novas.add(o);
        continue;
      }
      final r = porId[o.operationId];
      if (r == null) {
        // Sem resultado para esta operação: desconhecido, reenvia depois.
        novas.add(o.copyWith(estado: EstadoOperacao.pendente));
        houveErroTransitorio = true;
        continue;
      }
      final resultado = r['resultado'] as String? ?? '';
      switch (resultado) {
        case 'aceito' || 'ja_aplicado':
          _confirmar(conf, o, em);
          tocadas.add(o.disciplinaId);
        case 'parcial':
          final itens = (r['itens'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final problemas = [
            for (final i in itens)
              if (i['resultado'] == 'conflito' || i['resultado'] == 'recusado')
                ItemComProblema.fromJson(i),
          ];
          final comProblema = {for (final p in problemas) p.alunoDisciplinaId};
          final aceitos = [
            for (final it in o.corpo['notas'] as List<dynamic>)
              if (!comProblema.contains(
                ((it as Map)['alunoDisciplinaId'] as num).toInt(),
              ))
                it,
          ];
          _confirmarNotas(conf, o, aceitos, em);
          final restantes = [
            for (final it in o.corpo['notas'] as List<dynamic>)
              if (comProblema.contains(
                ((it as Map)['alunoDisciplinaId'] as num).toInt(),
              ))
                it,
          ];
          novas.add(
            o.copyWith(
              corpo: {'notas': restantes},
              itens: problemas,
              estado: problemas.any((p) => p.conflito)
                  ? EstadoOperacao.conflito
                  : EstadoOperacao.recusado,
              codigo: r['codigo'] as String?,
              mensagem: r['mensagem'] as String?,
            ),
          );
          tocadas.add(o.disciplinaId);
        case 'conflito' || 'recusado':
          final itens = [
            for (final i in (r['itens'] as List<dynamic>? ?? const []))
              if (i is Map<String, dynamic>) ItemComProblema.fromJson(i),
          ];
          novas.add(
            o.copyWith(
              estado: resultado == 'conflito'
                  ? EstadoOperacao.conflito
                  : EstadoOperacao.recusado,
              codigo: r['codigo'] as String?,
              mensagem: r['mensagem'] as String?,
              detalhes: r['detalhes'] as Map<String, dynamic>?,
              atual: r['atual'] as Map<String, dynamic>?,
              itens: itens,
            ),
          );
          tocadas.add(o.disciplinaId);
        default:
          // `erro` (OCUPADO, ERRO_INTERNO) ou desconhecido: transitório.
          novas.add(o.copyWith(estado: EstadoOperacao.pendente));
          houveErroTransitorio = true;
      }
    }
    await _gravar(novas, conf: conf);
    if (houveErroTransitorio) _agendarRecuo();
  });

  void _confirmar(Map<String, dynamic> conf, OperacaoFila o, String em) {
    switch (o.tipo) {
      case TipoOperacao.chamada:
        conf['chamada:${o.alvoId}'] = {
          'em': em,
          'alunos': {
            for (final a in o.corpo['alunos'] as List<dynamic>)
              '${(a as Map)['alunoDisciplinaId']}': a['slots'],
          },
        };
      case TipoOperacao.conteudo:
        conf['conteudo:${o.alvoId}'] = {
          'em': em,
          'conteudo': o.corpo['conteudo'],
        };
      case TipoOperacao.nota:
        _confirmarNotas(conf, o, o.corpo['notas'] as List<dynamic>, em);
    }
  }

  void _confirmarNotas(
    Map<String, dynamic> conf,
    OperacaoFila o,
    List<dynamic> itens,
    String em,
  ) {
    if (itens.isEmpty) return;
    final chave = 'nota:${o.alvoId}';
    final antes = conf[chave] as Map<String, dynamic>?;
    final notas = Map<String, dynamic>.from(
      antes?['notas'] as Map<String, dynamic>? ?? const {},
    );
    for (final it in itens) {
      final m = it as Map;
      notas['${m['alunoDisciplinaId']}'] = {
        'nota': m['nota'],
        'observacao': m['observacao'],
      };
    }
    conf[chave] = {'em': em, 'notas': notas};
  }
}
