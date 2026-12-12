import 'package:dio/dio.dart';

import '../models/dispositivo.dart';
import '../models/notificacao.dart';
import 'api_chamada.dart';

/// Rotas de notificações, dispositivos e preferências de push.
class NotificacoesApi {
  NotificacoesApi(Dio dio) : _c = ApiChamada(dio);

  final ApiChamada _c;

  Future<NotificacoesPagina> listar({
    int? antesDeId,
    int quantidade = 30,
  }) async => lerObjeto(
    await _c.dados(
      'GET',
      'notificacoes',
      query: <String, Object?>{
        'antesDeId': ?antesDeId,
        'quantidade': quantidade,
      },
    ),
    NotificacoesPagina.fromJson,
  );

  Future<int> contagemNaoLidas() async => lerJson(
    await _c.dados('GET', 'notificacoes/nao-lidas/contagem'),
    (j) => ((j as Map<String, dynamic>)['quantidade'] as num).toInt(),
  );

  Future<void> marcarLida(int id) => _c.vazio('POST', 'notificacoes/$id/lida');

  Future<void> marcarTodasLidas() => _c.vazio('POST', 'notificacoes/lidas');

  Future<List<PreferenciaPush>> preferencias() async => lerLista(
    await _c.dados('GET', 'preferencias-push'),
    PreferenciaPush.fromJson,
  );

  Future<void> definirPreferencia(String tipo, bool ativo) => _c.vazio(
    'PUT',
    'preferencias-push/${Uri.encodeComponent(tipo)}',
    corpo: <String, Object?>{'ativo': ativo},
  );

  Future<List<Dispositivo>> dispositivos() async =>
      lerLista(await _c.dados('GET', 'devices'), Dispositivo.fromJson);

  Future<void> revogarDispositivo(int id) => _c.vazio('DELETE', 'devices/$id');

  /// `null` limpa o token (o campo é enviado como `null`, não omitido).
  Future<void> definirPushToken(String? token) => _c.vazio(
    'PUT',
    'devices/push-token',
    corpo: <String, Object?>{'pushToken': token},
  );
}
