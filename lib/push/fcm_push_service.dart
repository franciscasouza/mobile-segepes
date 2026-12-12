// getToken/onTokenRefresh/deleteToken estão marcados como obsoletos no
// firebase_messaging 17 (a API nova, register/onRegistered, entrega o Firebase
// Installation ID). O servidor envia para o TOKEN DE REGISTRO do FCM
// (`PUT devices/push-token`); trocar a API sem confirmar que o servidor aceita
// o FID quebraria a entrega. Revisar quando o servidor for validado com FID.
// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'push_service.dart';

/// Push via Firebase Cloud Messaging. Só deve ser criado depois de
/// `Firebase.initializeApp()` ter dado certo. Nada aqui escreve em log.
class FcmPushService implements PushService {
  FcmPushService({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  final FirebaseMessaging _messaging;

  final _token = StreamController<String>.broadcast();
  final _toque = StreamController<PushRecebido>.broadcast();
  final _primeiroPlano = StreamController<PushRecebido>.broadcast();
  final List<StreamSubscription<Object?>> _assinaturas = [];
  bool _iniciado = false;

  @override
  Stream<String> get tokenRenovado => _token.stream;

  @override
  Stream<PushRecebido> get aoTocar => _toque.stream;

  @override
  Stream<PushRecebido> get emPrimeiroPlano => _primeiroPlano.stream;

  @override
  Future<void> iniciar() async {
    if (_iniciado) return;
    _iniciado = true;

    _assinaturas
      ..add(_messaging.onTokenRefresh.listen(_token.add, onError: _ignorar))
      ..add(
        FirebaseMessaging.onMessage.listen(
          (m) => _primeiroPlano.add(PushRecebido.deData(m.data)),
          onError: _ignorar,
        ),
      )
      ..add(
        FirebaseMessaging.onMessageOpenedApp.listen(
          (m) => _toque.add(PushRecebido.deData(m.data)),
          onError: _ignorar,
        ),
      );

    try {
      // Negar a permissão não é erro: o app só fica sem notificações.
      await _messaging.requestPermission();
    } catch (_) {}

    try {
      // App aberto a partir de uma notificação (estava fechado).
      final inicial = await _messaging.getInitialMessage();
      if (inicial != null) _toque.add(PushRecebido.deData(inicial.data));
    } catch (_) {}
  }

  void _ignorar(Object _) {}

  @override
  Future<String?> obterToken() async {
    try {
      return await _messaging.getToken();
    } catch (_) {
      // Por exemplo, iOS ainda sem o token APNs: chega depois por
      // `tokenRenovado`.
      return null;
    }
  }

  @override
  Future<void> apagarToken() async {
    try {
      await _messaging.deleteToken();
    } catch (_) {}
  }
}
