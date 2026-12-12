import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';

@immutable
class Notificacao {
  const Notificacao({
    required this.id,
    required this.titulo,
    required this.mensagem,
    required this.data,
    required this.lida,
    required this.tipo,
    this.entidadeRelacionadaId,
    this.entidadeRelacionadaTipo,
  });

  factory Notificacao.fromJson(Map<String, dynamic> json) => Notificacao(
    id: json['id'] as int,
    titulo: json['titulo'] as String,
    mensagem: json['mensagem'] as String,
    // Horário do servidor sem fuso: horário de parede, nunca convertido.
    data: parseHorarioDeParede(json['data'] as String),
    lida: json['lida'] as bool? ?? false,
    // `tipo` fica como texto: valor desconhecido nunca quebra a tela.
    tipo: json['tipo'] as String? ?? '',
    entidadeRelacionadaId: json['entidadeRelacionadaId'] as int?,
    entidadeRelacionadaTipo: json['entidadeRelacionadaTipo'] as String?,
  );

  final int id;
  final String titulo;
  final String mensagem;

  /// Horário de parede (sem fuso). Não chamar `toLocal()`/`toUtc()`.
  final DateTime data;
  final bool lida;
  final String tipo;
  final int? entidadeRelacionadaId;
  final String? entidadeRelacionadaTipo;
}

@immutable
class NotificacoesPagina {
  const NotificacoesPagina({required this.itens, this.proximoAntesDeId});

  factory NotificacoesPagina.fromJson(Map<String, dynamic> json) =>
      NotificacoesPagina(
        itens: List.unmodifiable(
          (json['itens'] as List<dynamic>? ?? const <dynamic>[]).map(
            (e) => Notificacao.fromJson(e as Map<String, dynamic>),
          ),
        ),
        proximoAntesDeId: json['proximoAntesDeId'] as int?,
      );

  final List<Notificacao> itens;
  final int? proximoAntesDeId;
}
