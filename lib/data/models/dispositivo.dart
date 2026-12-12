import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';

@immutable
class Dispositivo {
  const Dispositivo({
    required this.id,
    required this.plataforma,
    required this.ehEsteDispositivo,
    this.modelo,
    this.versaoApp,
    this.ultimoAcessoEm,
  });

  factory Dispositivo.fromJson(Map<String, dynamic> json) => Dispositivo(
    id: json['id'] as int,
    plataforma: json['plataforma'] as String? ?? '',
    modelo: json['modelo'] as String?,
    versaoApp: json['versaoApp'] as String?,
    ultimoAcessoEm: _instanteOpcional(json['ultimoAcessoEm']),
    ehEsteDispositivo: json['ehEsteDispositivo'] as bool? ?? false,
  );

  final int id;
  final String plataforma;
  final String? modelo;
  final String? versaoApp;
  final DateTime? ultimoAcessoEm;
  final bool ehEsteDispositivo;
}

/// Campo opcional: nulo ou malformado vira `null` em vez de derrubar o modelo.
DateTime? _instanteOpcional(Object? valor) {
  if (valor is! String) return null;
  try {
    return parseInstante(valor);
  } on FormatException {
    return null;
  }
}

@immutable
class PreferenciaPush {
  const PreferenciaPush({required this.tipo, required this.ativo});

  factory PreferenciaPush.fromJson(Map<String, dynamic> json) =>
      PreferenciaPush(
        tipo: json['tipo'] as String,
        ativo: json['ativo'] as bool? ?? true,
      );

  final String tipo;
  final bool ativo;
}
