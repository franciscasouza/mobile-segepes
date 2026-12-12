import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/env.dart';
import 'data/api/auth_api.dart';
import 'data/api/dio_factory.dart';
import 'data/api/me_api.dart';
import 'data/storage/device_info.dart';
import 'data/storage/secure_store.dart';
import 'data/storage/session_store.dart';
import 'features/auth/auth_controller.dart';

/// URL base da API (`--dart-define=API_BASE_URL`), sem barra final.
final envProvider = Provider<String>((ref) => Env.apiBaseUrl);

/// Armazenamento seguro do sistema (Keychain/Keystore).
final secureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

/// UMA única instância de [SessionStore] para o app inteiro: a guarda contra
/// corrida do `instalacaoId`/`chaveBancoLocal` vale por instância. Não
/// observa nada, para nunca ser recriado.
final sessionStoreProvider = Provider<SessionStore>(
  (ref) => SessionStore(ref.read(secureStoreProvider)),
);

/// Adapter HTTP dos dois Dio; `null` usa o padrão do Dio. Existe para
/// testes (adapter falso, sem rede).
final httpAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

final deviceInfoProvider = Provider<DeviceInfo>((ref) => PlatformDeviceInfo());

/// Dio sem autenticação (login e refresh).
final rawDioProvider = Provider<Dio>(
  (ref) => buildRawDio(
    baseUrl: ref.read(envProvider),
    adapter: ref.read(httpAdapterProvider),
  ),
);

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.read(rawDioProvider)),
);

/// Dio autenticado. A sessão expirada (refresh recusado) chega ao
/// `AuthController.sessaoExpirou`; a leitura é preguiçosa (no callback) para
/// não criar dependência circular com o controlador.
final authedDioProvider = Provider<Dio>(
  (ref) => buildAuthedDio(
    baseUrl: ref.read(envProvider),
    sessions: ref.read(sessionStoreProvider),
    refresh: (refreshToken, instalacaoId) => ref
        .read(authApiProvider)
        .refresh(refreshToken: refreshToken, instalacaoId: instalacaoId),
    onSessionExpired: () =>
        ref.read(authControllerProvider.notifier).sessaoExpirou(),
    adapter: ref.read(httpAdapterProvider),
  ),
);

final meApiProvider = Provider<MeApi>(
  (ref) => MeApi(ref.read(authedDioProvider)),
);

/// Gancho: apaga o cache de leitura inteiro. Padrão: nada. A Task 8/9 liga
/// ao `CacheStore.clear()`.
final limparCachesProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);

/// Gancho chamado quando a sessão local termina (logout ou expiração).
/// Padrão: nada.
final aoEncerrarSessaoProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);
