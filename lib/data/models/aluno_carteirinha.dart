import 'package:flutter/foundation.dart';

import 'json_helpers.dart';

@immutable
class Carteirinha {
  const Carteirinha({
    required this.nome,
    required this.matricula,
    required this.nomeInstituicao,
    required this.curso,
    required this.turma,
    required this.urlValidacao,
    required this.emitidaEm,
    required this.expiraEm,
  });

  factory Carteirinha.fromJson(Map<String, dynamic> json) => Carteirinha(
    nome: json['nome'] as String,
    matricula: json['matricula'] as String? ?? '',
    nomeInstituicao: json['nomeInstituicao'] as String? ?? '',
    curso: json['curso'] as String? ?? '',
    turma: json['turma'] as String? ?? '',
    urlValidacao: json['urlValidacao'] as String,
    emitidaEm: instanteOpcional(json['emitidaEm']),
    expiraEm: instanteOpcional(json['expiraEm']),
  );

  final String nome;
  final String matricula;
  final String nomeInstituicao;
  final String curso;
  final String turma;

  /// O app desenha o QR a partir desta URL (o servidor não envia imagem).
  final String urlValidacao;

  /// O servidor a declara anulável (`DateTimeOffset?`); nulo = sem a linha
  /// "Emitida em" na tela.
  final DateTime? emitidaEm;
  final DateTime? expiraEm;

  @override
  String toString() => 'Carteirinha()';
}
