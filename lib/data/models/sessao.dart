import 'package:flutter/foundation.dart';

import '../../core/format/formatters.dart';

/// Perfil de um contexto. Tolerante: texto desconhecido vira [desconhecido].
enum PerfilApp {
  aluno,
  professor,
  desconhecido;

  /// Lê o texto do servidor ignorando caixa e espaços; nunca lança.
  static PerfilApp parse(String? valor) {
    switch (valor?.trim().toLowerCase()) {
      case 'aluno':
        return PerfilApp.aluno;
      case 'professor':
        return PerfilApp.professor;
      default:
        return PerfilApp.desconhecido;
    }
  }

  /// Texto trafegado na API (`POST auth/contexto`) e persistido.
  String get valorApi => switch (this) {
    PerfilApp.aluno => 'Aluno',
    PerfilApp.professor => 'Professor',
    PerfilApp.desconhecido => 'Desconhecido',
  };

  String get rotulo => switch (this) {
    PerfilApp.aluno => 'Aluno',
    PerfilApp.professor => 'Professor',
    PerfilApp.desconhecido => 'Perfil desconhecido',
  };
}

/// Instituição + perfil.
@immutable
class ContextoApp {
  const ContextoApp({
    required this.instituicaoId,
    required this.nomeInstituicao,
    required this.perfil,
  });

  factory ContextoApp.fromJson(Map<String, dynamic> json) => ContextoApp(
    instituicaoId: json['instituicaoId'] as int,
    nomeInstituicao: json['nomeInstituicao'] as String,
    perfil: PerfilApp.parse(json['perfil'] as String?),
  );

  final int instituicaoId;
  final String nomeInstituicao;
  final PerfilApp perfil;

  /// Corpo de `POST auth/contexto` (e persistência). `perfil` como
  /// "Aluno"/"Professor"; um perfil desconhecido não deve ser enviado.
  Map<String, dynamic> toJson() => {
    'instituicaoId': instituicaoId,
    'nomeInstituicao': nomeInstituicao,
    'perfil': perfil.valorApi,
  };

  @override
  bool operator ==(Object other) =>
      other is ContextoApp &&
      other.instituicaoId == instituicaoId &&
      other.nomeInstituicao == nomeInstituicao &&
      other.perfil == perfil;

  @override
  int get hashCode => Object.hash(instituicaoId, nomeInstituicao, perfil);
}

List<ContextoApp> _contextos(Object? lista) => List.unmodifiable(
  (lista as List<dynamic>? ?? const <dynamic>[]).map(
    (e) => ContextoApp.fromJson(e as Map<String, dynamic>),
  ),
);

/// Resposta de login/refresh/contexto/trocar-senha. Também é o que o
/// `SessionStore` persiste (`toJson`/`fromJson` simétricos).
@immutable
class SessaoApp {
  const SessaoApp({
    required this.accessToken,
    required this.accessTokenExpiraEm,
    required this.refreshToken,
    required this.refreshTokenExpiraEm,
    required this.deveTrocarSenha,
    required this.contextoAtual,
    required this.contextosDisponiveis,
  });

  factory SessaoApp.fromJson(Map<String, dynamic> json) => SessaoApp(
    accessToken: json['accessToken'] as String,
    accessTokenExpiraEm: parseInstante(json['accessTokenExpiraEm'] as String),
    refreshToken: json['refreshToken'] as String,
    refreshTokenExpiraEm: parseInstante(json['refreshTokenExpiraEm'] as String),
    deveTrocarSenha: json['deveTrocarSenha'] as bool? ?? false,
    contextoAtual: ContextoApp.fromJson(
      json['contextoAtual'] as Map<String, dynamic>,
    ),
    contextosDisponiveis: _contextos(json['contextosDisponiveis']),
  );

  final String accessToken;
  final DateTime accessTokenExpiraEm;
  final String refreshToken;
  final DateTime refreshTokenExpiraEm;
  final bool deveTrocarSenha;
  final ContextoApp contextoAtual;
  final List<ContextoApp> contextosDisponiveis;

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'accessTokenExpiraEm': accessTokenExpiraEm.toUtc().toIso8601String(),
    'refreshToken': refreshToken,
    'refreshTokenExpiraEm': refreshTokenExpiraEm.toUtc().toIso8601String(),
    'deveTrocarSenha': deveTrocarSenha,
    'contextoAtual': contextoAtual.toJson(),
    'contextosDisponiveis': contextosDisponiveis
        .map((c) => c.toJson())
        .toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is SessaoApp &&
      other.accessToken == accessToken &&
      other.accessTokenExpiraEm == accessTokenExpiraEm &&
      other.refreshToken == refreshToken &&
      other.refreshTokenExpiraEm == refreshTokenExpiraEm &&
      other.deveTrocarSenha == deveTrocarSenha &&
      other.contextoAtual == contextoAtual &&
      listEquals(other.contextosDisponiveis, contextosDisponiveis);

  @override
  int get hashCode => Object.hash(
    accessToken,
    accessTokenExpiraEm,
    refreshToken,
    refreshTokenExpiraEm,
    deveTrocarSenha,
    contextoAtual,
    Object.hashAll(contextosDisponiveis),
  );

  // Sem toString: evita vazar tokens em logs por engano.
}

/// Resposta de `GET me`: estado atual do servidor.
@immutable
class MeApp {
  const MeApp({
    required this.nome,
    required this.cpfMascarado,
    required this.contextoAtual,
    required this.contextosDisponiveis,
    required this.deveTrocarSenha,
  });

  factory MeApp.fromJson(Map<String, dynamic> json) => MeApp(
    nome: json['nome'] as String,
    cpfMascarado: json['cpfMascarado'] as String,
    contextoAtual: ContextoApp.fromJson(
      json['contextoAtual'] as Map<String, dynamic>,
    ),
    contextosDisponiveis: _contextos(json['contextosDisponiveis']),
    deveTrocarSenha: json['deveTrocarSenha'] as bool? ?? false,
  );

  final String nome;
  final String cpfMascarado;
  final ContextoApp contextoAtual;
  final List<ContextoApp> contextosDisponiveis;
  final bool deveTrocarSenha;
}
