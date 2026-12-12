import '../api/notificacoes_api.dart';
import '../models/dispositivo.dart';
import '../models/notificacao.dart';

/// Notificações, dispositivos e preferências de push. Nunca usa o cache de
/// dados. Lança sempre `AppException`.
class NotificacoesRepository {
  NotificacoesRepository(this._api);

  final NotificacoesApi _api;

  Future<NotificacoesPagina> listar({int? antesDeId, int quantidade = 30}) =>
      _api.listar(antesDeId: antesDeId, quantidade: quantidade);

  Future<int> contagemNaoLidas() => _api.contagemNaoLidas();

  Future<void> marcarLida(int id) => _api.marcarLida(id);

  Future<void> marcarTodasLidas() => _api.marcarTodasLidas();

  Future<List<PreferenciaPush>> preferencias() => _api.preferencias();

  Future<void> definirPreferencia(String tipo, bool ativo) =>
      _api.definirPreferencia(tipo, ativo);

  Future<List<Dispositivo>> dispositivos() => _api.dispositivos();

  Future<void> revogarDispositivo(int id) => _api.revogarDispositivo(id);

  /// `null` limpa o token no servidor.
  Future<void> definirPushToken(String? token) => _api.definirPushToken(token);
}
