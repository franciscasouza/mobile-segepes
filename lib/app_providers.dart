import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/env.dart';
import 'data/api/aluno_api.dart';
import 'data/api/auth_api.dart';
import 'data/api/dio_factory.dart';
import 'data/api/me_api.dart';
import 'data/api/notificacoes_api.dart';
import 'data/api/professor_api.dart';
import 'data/cache/app_database.dart';
import 'data/cache/cache_store.dart';
import 'data/cache/lazy_cache_store.dart';
import 'data/fila/fila_store.dart';
import 'data/fila/relogio_captura.dart';
import 'data/repositories/aluno_repository.dart';
import 'data/repositories/notificacoes_repository.dart';
import 'data/repositories/professor_repository.dart';
import 'data/repositories/solicitacao_arquivo_store.dart';
import 'data/storage/device_info.dart';
import 'data/storage/marca_de_instalacao.dart';
import 'data/storage/secure_store.dart';
import 'data/storage/session_store.dart';
import 'features/auth/auth_controller.dart';

/// URL base da API (`--dart-define=API_BASE_URL`), sem barra final.
final envProvider = Provider<String>((ref) => Env.apiBaseUrl);

/// Armazenamento seguro do sistema (Keychain/Keystore).
final secureStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

/// Marca de primeira execução (instalação nova apaga o que sobrou no
/// armazenamento seguro). Padrão `null` (sem conferência), para testes sem
/// `path_provider`; o `main.dart` sobrescreve com [ArquivoMarcaDeInstalacao].
final marcaDeInstalacaoProvider = Provider<MarcaDeInstalacao?>((ref) => null);

/// UMA única instância de [SessionStore] para o app inteiro: a guarda contra
/// corrida do `instalacaoId`/`chaveBancoLocal` e a limpeza de instalação
/// nova valem por instância. Não observa nada, para nunca ser recriado.
final sessionStoreProvider = Provider<SessionStore>(
  (ref) => SessionStore(
    ref.read(secureStoreProvider),
    marca: ref.read(marcaDeInstalacaoProvider),
  ),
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
/// `AuthController.sessaoExpirou` e o `403 SENHA_TROCA_OBRIGATORIA` ao
/// `AuthController.senhaTrocaExigida`; a leitura é preguiçosa (no callback) para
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
    onSenhaTrocaObrigatoria: () => unawaited(
      ref.read(authControllerProvider.notifier).senhaTrocaExigida(),
    ),
    adapter: ref.read(httpAdapterProvider),
  ),
);

final meApiProvider = Provider<MeApi>(
  (ref) => MeApi(ref.read(authedDioProvider)),
);

/// Cache de leitura criptografado (Drift + SQLCipher), aberto só no primeiro
/// uso e uma única vez. Se não abrir, as leituras seguem sem cache (nunca cai
/// para banco sem criptografia). Testes sobrescrevem com `InMemoryCacheStore`.
final cacheStoreProvider = Provider<CacheStore>((ref) {
  final sessions = ref.read(sessionStoreProvider);
  return LazyCacheStore(() async {
    final chave = await sessions.chaveBancoLocal();
    return DriftCacheStore(
      AppDatabase(await abrirBancoCriptografado(chave: chave)),
    );
  }, apagarArquivos: apagarBancoCriptografado);
});

/// PDFs baixados das solicitações (arquivo temporário privado).
final solicitacaoArquivoStoreProvider = Provider<SolicitacaoArquivoStore>(
  (ref) => SolicitacaoArquivoStore(),
);

final alunoApiProvider = Provider<AlunoApi>(
  (ref) => AlunoApi(ref.read(authedDioProvider)),
);

final alunoRepositoryProvider = Provider<AlunoRepository>(
  (ref) => AlunoRepository(
    api: ref.read(alunoApiProvider),
    cache: ref.read(cacheStoreProvider),
    arquivos: ref.read(solicitacaoArquivoStoreProvider),
  ),
);

final professorApiProvider = Provider<ProfessorApi>(
  (ref) => ProfessorApi(ref.read(authedDioProvider)),
);

/// Banco da fila offline do professor: arquivo próprio, que o login, o
/// logout e a troca de contexto NÃO apagam (só `limparCachesProvider` apaga o
/// cache de leitura).
final bancoDaFilaProvider = Provider<CacheStore>((ref) {
  final sessions = ref.read(sessionStoreProvider);
  return LazyCacheStore(() async {
    final chave = await sessions.chaveBancoLocal();
    return DriftCacheStore(AppDatabase(await abrirBancoDaFila(chave: chave)));
  }, apagarArquivos: apagarBancoDaFila);
});

final relogioCapturaProvider = Provider<RelogioCaptura>(
  (ref) => RelogioCaptura(armazenamento: ref.read(bancoDaFilaProvider)),
);

final filaStoreProvider = Provider<FilaStore>(
  (ref) => FilaStore(ref.read(bancoDaFilaProvider)),
);

final professorRepositoryProvider = Provider<ProfessorRepository>(
  (ref) => ProfessorRepository(
    api: ref.read(professorApiProvider),
    cache: ref.read(cacheStoreProvider),
    aoReceberHoraDoServidor: (instante) =>
        ref.read(relogioCapturaProvider).registrarHoraDoServidor(instante),
  ),
);

final notificacoesApiProvider = Provider<NotificacoesApi>(
  (ref) => NotificacoesApi(ref.read(authedDioProvider)),
);

final notificacoesRepositoryProvider = Provider<NotificacoesRepository>(
  (ref) => NotificacoesRepository(ref.read(notificacoesApiProvider)),
);

/// Gancho (login, logout, troca de contexto): apaga o cache de leitura E os
/// PDFs baixados. Os dois sempre são tentados; se algum falhar o primeiro
/// erro sobe depois (o login falha fechado em vez de manter dado antigo).
final limparCachesProvider = Provider<Future<void> Function()>((ref) {
  final cache = ref.read(cacheStoreProvider);
  final arquivos = ref.read(solicitacaoArquivoStoreProvider);
  return () async {
    Object? erro;
    StackTrace? pilha;
    try {
      await cache.clear();
    } on Object catch (e, s) {
      erro = e;
      pilha = s;
    }
    try {
      await arquivos.limpar();
    } on Object catch (e, s) {
      erro ??= e;
      pilha ??= s;
    }
    if (erro != null) Error.throwWithStackTrace(erro, pilha!);
  };
});

/// Gancho chamado quando a sessão local termina (logout ou expiração).
/// Padrão: nada (testes sem binding); o `main.dart` sobrescreve com
/// `limparImagensDecodificadas`.
final aoEncerrarSessaoProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);
