import 'dart:convert';

import 'app_exception.dart';

const _msgRequisicaoInvalida = 'Requisição inválida.';
const _msgManutencao = 'Sistema em manutenção. Tente novamente mais tarde.';

/// Traduz uma resposta HTTP (ou falha de transporte) em [AppException].
/// Função pura: não faz I/O e não lança.
///
/// [body] pode ser um mapa já decodificado, texto (JSON, HTML ou texto puro,
/// como o `429`) ou nulo. Reage ao `code` do servidor, nunca ao texto.
AppException mapError({
  int? statusCode,
  Object? body,
  bool transportFailure = false,
}) {
  if (transportFailure) {
    return const AppException(
      code: AppErrorCode.offline,
      message: 'Sem conexão. Verifique sua internet e tente novamente.',
    );
  }

  // 429 vem em texto puro: não tentar ler JSON.
  if (statusCode == 429) {
    return AppException(
      code: AppErrorCode.muitasRequisicoes,
      statusCode: statusCode,
      message:
          'Muitas tentativas em pouco tempo. Aguarde um momento e tente novamente.',
    );
  }

  final envelope = _asMap(body);
  final rawCode = _text(envelope?['code']);
  final serverMessage = _text(envelope?['message']);

  AppException build(AppErrorCode code, String fallback,
          {bool useServerMessage = true}) =>
      AppException(
        code: code,
        statusCode: statusCode,
        rawCode: rawCode,
        message: (useServerMessage ? serverMessage : null) ?? fallback,
      );

  switch (statusCode) {
    case 401:
      return switch (rawCode) {
        'SESSAO_INVALIDA' => build(AppErrorCode.sessaoInvalida,
            'Sua sessão expirou. Entre novamente.'),
        'CREDENCIAIS_INVALIDAS' => build(AppErrorCode.credenciaisInvalidas,
            'CPF ou senha inválidos.'),
        // NAO_AUTENTICADO ou 401 fora do envelope: um refresh resolve.
        _ => build(AppErrorCode.naoAutenticado,
            'Sessão não autenticada. Entre novamente.'),
      };
    case 403:
      return switch (rawCode) {
        'PERFIL_NAO_DISPONIVEL_NO_APP' => build(
            AppErrorCode.perfilNaoDisponivel,
            'O app é só para alunos e professores.'),
        'SENHA_TROCA_OBRIGATORIA' => build(AppErrorCode.senhaTrocaObrigatoria,
            'É preciso trocar a senha antes de continuar.'),
        _ => build(AppErrorCode.semPermissao,
            'Você não tem permissão para esta ação.'),
      };
    case 400:
      return build(AppErrorCode.requisicaoInvalida, _msgRequisicaoInvalida);
    case 404:
      return build(AppErrorCode.naoEncontrado, 'Este item não existe mais.',
          useServerMessage: false);
    case 503 when rawCode == 'MANUTENCAO':
      return build(AppErrorCode.manutencao, _msgManutencao);
  }

  if (statusCode != null && statusCode >= 500 && statusCode <= 599) {
    return build(AppErrorCode.erroInterno,
        'Algo deu errado do nosso lado. Tente novamente.',
        useServerMessage: false);
  }

  return AppException(
    code: AppErrorCode.desconhecido,
    statusCode: statusCode,
    rawCode: rawCode,
    message: 'Não foi possível concluir a operação. Tente novamente.',
  );
}

/// Devolve `body['data']` do envelope de sucesso (`ApiResponse<T>`), ou
/// `null` se o corpo não for um envelope.
Object? unwrapData(Object? body) {
  final map = _asMap(body);
  return map?['data'];
}

Map<String, Object?>? _asMap(Object? body) {
  if (body is Map) {
    return body.map((k, v) => MapEntry(k.toString(), v));
  }
  if (body is String) {
    final t = body.trimLeft();
    if (!t.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(t);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } on FormatException {
      return null;
    }
  }
  return null;
}

String? _text(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}
