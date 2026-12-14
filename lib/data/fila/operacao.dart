import 'package:flutter/foundation.dart';

import 'relogio_captura.dart';

/// Tipos que vão para a fila offline (contrato §4.6 a §4.8). Aulas e
/// avaliações (criar, editar, cancelar) são só online e nunca entram aqui.
enum TipoOperacao {
  chamada,
  conteudo,
  nota;

  static TipoOperacao deNome(String n) =>
      TipoOperacao.values.firstWhere((t) => t.name == n);
}

/// Estado local do item na fila (controle do app). `aceito`/`ja_aplicado`
/// tiram o item da fila; não há estado "concluído" guardado.
enum EstadoOperacao {
  pendente,
  enviando,
  conflito,
  recusado;

  static EstadoOperacao deNome(String n) => EstadoOperacao.values.firstWhere(
    (e) => e.name == n,
    orElse: () => EstadoOperacao.pendente,
  );
}

/// Resultado de um item (aluno) de uma operação, quando o servidor pede
/// atenção: conflito (com o valor `atual`) ou recusa (com código).
@immutable
class ItemComProblema {
  const ItemComProblema({
    required this.alunoDisciplinaId,
    required this.resultado,
    this.codigo,
    this.mensagem,
    this.atual,
    this.detalhes,
  });

  factory ItemComProblema.fromJson(Map<String, dynamic> j) => ItemComProblema(
    alunoDisciplinaId: (j['alunoDisciplinaId'] as num).toInt(),
    resultado: j['resultado'] as String? ?? '',
    codigo: j['codigo'] as String?,
    mensagem: j['mensagem'] as String?,
    atual: j['atual'] as Map<String, dynamic>?,
    detalhes: j['detalhes'] as Map<String, dynamic>?,
  );

  final int alunoDisciplinaId;

  /// `conflito` ou `recusado` (texto do servidor).
  final String resultado;
  final String? codigo;
  final String? mensagem;
  final Map<String, dynamic>? atual;
  final Map<String, dynamic>? detalhes;

  bool get conflito => resultado == 'conflito';

  Map<String, Object?> toJson() => {
    'alunoDisciplinaId': alunoDisciplinaId,
    'resultado': resultado,
    'codigo': ?codigo,
    'mensagem': ?mensagem,
    'atual': ?atual,
    'detalhes': ?detalhes,
  };
}

/// Um lançamento feito no aparelho, à espera do servidor. [corpo] tem os
/// campos próprios do tipo, já no formato do contrato (`alunos`, ou
/// `conteudo` + `base`, ou `notas`). Os textos de [descricao] e [rotulos]
/// ficam só no aparelho (banco criptografado) e nunca vão para log.
@immutable
class OperacaoFila {
  const OperacaoFila({
    required this.operationId,
    required this.tipo,
    required this.disciplinaId,
    required this.alvoId,
    required this.descricao,
    required this.criadaEm,
    required this.capturado,
    required this.corpo,
    this.estado = EstadoOperacao.pendente,
    this.codigo,
    this.mensagem,
    this.detalhes,
    this.atual,
    this.itens = const [],
    this.rotulos = const {},
  });

  factory OperacaoFila.fromJson(Map<String, dynamic> j) => OperacaoFila(
    operationId: j['operationId'] as String,
    tipo: TipoOperacao.deNome(j['tipo'] as String),
    disciplinaId: (j['disciplinaId'] as num).toInt(),
    alvoId: (j['alvoId'] as num).toInt(),
    descricao: j['descricao'] as String? ?? '',
    criadaEm: DateTime.parse(j['criadaEm'] as String),
    capturado: Capturado.fromJson(j['capturado'] as Map<String, dynamic>),
    corpo: Map<String, dynamic>.unmodifiable(j['corpo'] as Map),
    estado: EstadoOperacao.deNome(j['estado'] as String? ?? ''),
    codigo: j['codigo'] as String?,
    mensagem: j['mensagem'] as String?,
    detalhes: j['detalhes'] as Map<String, dynamic>?,
    atual: j['atual'] as Map<String, dynamic>?,
    itens: List.unmodifiable(
      (j['itens'] as List<dynamic>? ?? const []).map(
        (e) => ItemComProblema.fromJson(e as Map<String, dynamic>),
      ),
    ),
    rotulos: {
      for (final e
          in (j['rotulos'] as Map<String, dynamic>? ?? const {}).entries)
        int.parse(e.key): e.value as String,
    },
  );

  final String operationId;
  final TipoOperacao tipo;
  final int disciplinaId;

  /// `aulaId` (chamada, conteúdo) ou `avaliacaoId` (nota).
  final int alvoId;
  final String descricao;
  final DateTime criadaEm;
  final Capturado capturado;
  final Map<String, dynamic> corpo;
  final EstadoOperacao estado;
  final String? codigo;
  final String? mensagem;
  final Map<String, dynamic>? detalhes;

  /// Valor atual do servidor num conflito de conteúdo.
  final Map<String, dynamic>? atual;

  /// Alunos em conflito ou recusados (chamada e nota).
  final List<ItemComProblema> itens;

  /// Nome de cada aluno citado, para mostrar sem o pacote.
  final Map<int, String> rotulos;

  bool get precisaAtencao =>
      estado == EstadoOperacao.conflito || estado == EstadoOperacao.recusado;

  OperacaoFila copyWith({
    EstadoOperacao? estado,
    Map<String, dynamic>? corpo,
    String? codigo,
    String? mensagem,
    Map<String, dynamic>? detalhes,
    Map<String, dynamic>? atual,
    List<ItemComProblema>? itens,
    bool limparResultado = false,
  }) => OperacaoFila(
    operationId: operationId,
    tipo: tipo,
    disciplinaId: disciplinaId,
    alvoId: alvoId,
    descricao: descricao,
    criadaEm: criadaEm,
    capturado: capturado,
    corpo: corpo ?? this.corpo,
    estado: estado ?? this.estado,
    codigo: limparResultado ? null : (codigo ?? this.codigo),
    mensagem: limparResultado ? null : (mensagem ?? this.mensagem),
    detalhes: limparResultado ? null : (detalhes ?? this.detalhes),
    atual: limparResultado ? null : (atual ?? this.atual),
    itens: limparResultado ? const [] : (itens ?? this.itens),
    rotulos: rotulos,
  );

  /// O objeto que vai dentro de `operacoes` no `sync`.
  Map<String, Object?> paraEnvio() => {
    'operationId': operationId,
    'tipo': tipo.name,
    'capturado': capturado.toJson(),
    if (tipo == TipoOperacao.nota) 'avaliacaoId': alvoId else 'aulaId': alvoId,
    ...corpo,
  };

  Map<String, Object?> toJson() => {
    'operationId': operationId,
    'tipo': tipo.name,
    'disciplinaId': disciplinaId,
    'alvoId': alvoId,
    'descricao': descricao,
    'criadaEm': criadaEm.toUtc().toIso8601String(),
    'capturado': capturado.toJson(),
    'corpo': corpo,
    'estado': estado.name,
    'codigo': ?codigo,
    'mensagem': ?mensagem,
    'detalhes': ?detalhes,
    'atual': ?atual,
    'itens': [for (final i in itens) i.toJson()],
    'rotulos': {for (final e in rotulos.entries) '${e.key}': e.value},
  };
}
