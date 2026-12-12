import 'package:flutter_riverpod/flutter_riverpod.dart';

/// O que o app precisa saber de um push: só o tipo e o id da notificação. O
/// texto do push é genérico e o conteúdo é buscado no servidor, então o
/// payload nunca leva dado pessoal. Sem `toString`.
class PushRecebido {
  const PushRecebido({this.tipo, this.notificacaoId});

  /// A partir do `data` do FCM. Tolerante: qualquer campo ausente ou fora do
  /// formato vira `null`, nunca lança.
  factory PushRecebido.deData(Map<String, dynamic> data) {
    final tipo = data['tipo'];
    final id = data['notificacaoId'];
    return PushRecebido(
      tipo: tipo?.toString(),
      notificacaoId: id == null ? null : int.tryParse(id.toString()),
    );
  }

  /// Texto numérico do servidor (`"1"|"2"|"3"`); outros valores são mantidos
  /// como vieram (o app não decide nada a partir dele).
  final String? tipo;
  final int? notificacaoId;
}

/// Fronteira com o serviço de push. A implementação real (FCM) só existe
/// quando o Firebase está configurado; sem ele (e nos testes) vale o
/// [NoopPushService].
abstract class PushService {
  /// Pede permissão e começa a escutar. Idempotente. Os fluxos abaixo devem
  /// ser assinados ANTES de chamar este método (são broadcast: um evento sem
  /// ouvinte se perde, inclusive o toque que abriu o app).
  Future<void> iniciar();

  /// Token novo depois de uma renovação.
  Stream<String> get tokenRenovado;

  /// Usuário tocou numa notificação (app em segundo plano ou fechado).
  Stream<PushRecebido> get aoTocar;

  /// Push que chegou com o app aberto.
  Stream<PushRecebido> get emPrimeiroPlano;

  /// `null` quando ainda não há token (ou o usuário negou a permissão).
  Future<String?> obterToken();

  /// Apaga o token só neste aparelho (nunca chama a API).
  Future<void> apagarToken();
}

/// Não faz nada: Firebase não configurado e testes.
class NoopPushService implements PushService {
  @override
  Future<void> iniciar() async {}

  @override
  Stream<String> get tokenRenovado => const Stream<String>.empty();

  @override
  Stream<PushRecebido> get aoTocar => const Stream<PushRecebido>.empty();

  @override
  Stream<PushRecebido> get emPrimeiroPlano =>
      const Stream<PushRecebido>.empty();

  @override
  Future<String?> obterToken() async => null;

  @override
  Future<void> apagarToken() async {}
}

/// Serviço de push do app. O padrão é no-op; `main.dart` troca por
/// `FcmPushService` quando o Firebase inicializa.
final pushServiceProvider = Provider<PushService>((ref) => NoopPushService());
