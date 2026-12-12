import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/data/api/auth_api.dart';
import 'package:segepes_app/data/api/me_api.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/storage/device_info.dart';
import 'package:segepes_app/data/storage/session_store.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_secure_store.dart';

const _escola = ContextoApp(
  instituicaoId: 7,
  nomeInstituicao: 'Escola X',
  perfil: PerfilApp.aluno,
);
const _escolaProfessor = ContextoApp(
  instituicaoId: 7,
  nomeInstituicao: 'Escola X',
  perfil: PerfilApp.professor,
);

SessaoApp _sessao({
  String access = 'access-1',
  String refresh = 'refresh-1',
  bool deveTrocarSenha = false,
  ContextoApp contexto = _escola,
}) => SessaoApp(
  accessToken: access,
  accessTokenExpiraEm: DateTime.parse('2026-12-12T03:15:00Z'),
  refreshToken: refresh,
  refreshTokenExpiraEm: DateTime.parse('2027-01-11T03:00:00Z'),
  deveTrocarSenha: deveTrocarSenha,
  contextoAtual: contexto,
  contextosDisponiveis: const [_escolaProfessor, _escola],
);

MeApp _me({bool deveTrocarSenha = false}) => MeApp(
  nome: 'Nome Exemplo',
  cpfMascarado: '***.***.***-00',
  contextoAtual: _escola,
  contextosDisponiveis: const [_escolaProfessor, _escola],
  deveTrocarSenha: deveTrocarSenha,
);

AppException _erro(
  AppErrorCode code, [
  String message = 'mensagem do servidor',
]) => AppException(code: code, message: message);

/// `MeApi` falsa: cada operação é um `Future` programável.
class FakeMeApi implements MeApi {
  Future<MeApp> Function() onMe = () async => throw StateError('me');
  Future<SessaoApp> Function(String, String, String)? onTrocarSenha;
  Future<SessaoApp> Function(ContextoApp)? onTrocarContexto;
  Future<void> Function() onLogout = () async {};
  final chamadas = <String>[];

  @override
  Future<MeApp> me() {
    chamadas.add('me');
    return onMe();
  }

  @override
  Future<SessaoApp> trocarSenha({
    required String senhaAtual,
    required String novaSenha,
    required String confirmarSenha,
  }) {
    chamadas.add('trocarSenha');
    return onTrocarSenha!(senhaAtual, novaSenha, confirmarSenha);
  }

  @override
  Future<SessaoApp> trocarContexto(ContextoApp contexto) {
    chamadas.add('trocarContexto');
    return onTrocarContexto!(contexto);
  }

  @override
  Future<void> logout() {
    chamadas.add('logout');
    return onLogout();
  }
}

class FakeAuthApi implements AuthApi {
  Future<SessaoApp> Function() onLogin = () async => throw StateError('login');
  final logins = <Map<String, Object?>>[];

  @override
  Future<SessaoApp> login({
    required String cpf,
    required String senha,
    required String instalacaoId,
    required DeviceDescriptor device,
  }) {
    logins.add({
      'cpf': cpf,
      'senha': senha,
      'instalacaoId': instalacaoId,
      'device': device,
    });
    return onLogin();
  }

  @override
  Future<SessaoApp> refresh({
    required String refreshToken,
    required String instalacaoId,
  }) => throw UnimplementedError();
}

class FakeDeviceInfo implements DeviceInfo {
  @override
  Future<DeviceDescriptor> describe() async => const DeviceDescriptor(
    plataforma: 'Android',
    versaoApp: '1.0.0',
    modelo: 'Aparelho Teste',
  );
}

/// Registra a ordem das escritas da sessão e permite simular falha de leitura.
class LogStore extends InMemorySecureStore {
  LogStore(this.log);

  final List<String> log;
  bool falharLeitura = false;
  int deletes = 0;

  @override
  Future<String?> read(String key) async {
    if (falharLeitura) throw PlatformException(code: 'keystore');
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (key == SessionStore.chaveSessao) log.add('salvar-sessao');
    return super.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    deletes++;
    return super.delete(key);
  }
}

void main() {
  late List<String> log;
  late LogStore secure;
  late FakeMeApi meApi;
  late FakeAuthApi authApi;
  late ProviderContainer container;

  AuthState estado() => container.read(authControllerProvider);
  AuthController controller() =>
      container.read(authControllerProvider.notifier);
  Future<void> guardar(SessaoApp s) async {
    await container.read(sessionStoreProvider).save(s);
    log.clear(); // a preparação do teste não conta como ação do controlador
  }

  ProviderContainer criar({Future<void> Function()? limpar}) {
    final c = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(secure),
        meApiProvider.overrideWithValue(meApi),
        authApiProvider.overrideWithValue(authApi),
        deviceInfoProvider.overrideWithValue(FakeDeviceInfo()),
        limparCachesProvider.overrideWithValue(
          limpar ??
              () async {
                log.add('limpar-caches');
              },
        ),
        aoEncerrarSessaoProvider.overrideWithValue(() async {
          log.add('ao-encerrar');
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    log = <String>[];
    secure = LogStore(log);
    meApi = FakeMeApi();
    authApi = FakeAuthApi();
    container = criar();
  });

  group('providers', () {
    test('sessionStoreProvider é uma única instância', () {
      final a = container.read(sessionStoreProvider);
      final b = container.read(sessionStoreProvider);
      expect(identical(a, b), isTrue);
    });

    test('estado inicial é AuthCarregando', () {
      expect(estado(), isA<AuthCarregando>());
    });
  });

  group('restaurar', () {
    test('restaurar_sem_sessao_vai_para_NaoAutenticado', () async {
      await controller().restaurar();

      final s = estado();
      expect(s, isA<NaoAutenticado>());
      expect((s as NaoAutenticado).mensagem, isNull);
      expect(meApi.chamadas, isEmpty);
    });

    test(
      'restaurar_com_falha_do_Keystore_vai_para_NaoAutenticado_sem_apagar',
      () async {
        await guardar(_sessao());
        final store = secure;
        store.falharLeitura = true;

        await controller().restaurar();

        expect(estado(), isA<NaoAutenticado>());
        expect(store.deletes, 0);
        expect(store.values.containsKey(SessionStore.chaveSessao), isTrue);
        expect(meApi.chamadas, isEmpty);
        expect(log, isNot(contains('limpar-caches')));
      },
    );

    test('restaurar_com_sessao_valida_chama_me_e_fica_Autenticado', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();

      await controller().restaurar();

      final s = estado();
      expect(s, isA<Autenticado>());
      expect((s as Autenticado).sessao, _sessao());
      expect(s.me?.nome, 'Nome Exemplo');
      expect(meApi.chamadas, ['me']);
    });

    test('restaurar_expoe_estado_provisorio_enquanto_espera_o_me', () async {
      await guardar(_sessao());
      meApi.onMe = () async {
        // O estado já não é AuthCarregando enquanto o servidor responde.
        expect(estado(), isA<Autenticado>());
        expect((estado() as Autenticado).me, isNull);
        return _me();
      };

      await controller().restaurar();

      expect((estado() as Autenticado).me, isNotNull);
    });

    test(
      'restaurar_com_me_deveTrocarSenha_vai_para_PrecisaTrocarSenha',
      () async {
        await guardar(_sessao());
        meApi.onMe = () async => _me(deveTrocarSenha: true);

        await controller().restaurar();

        expect(estado(), isA<PrecisaTrocarSenha>());
      },
    );

    test(
      'restaurar_com_sessao_guardada_com_troca_pendente_nao_libera',
      () async {
        await guardar(_sessao(deveTrocarSenha: true));
        meApi.onMe = () async => throw _erro(AppErrorCode.offline);

        await controller().restaurar();

        expect(estado(), isA<PrecisaTrocarSenha>());
      },
    );

    for (final code in [
      AppErrorCode.offline,
      AppErrorCode.erroInterno,
      AppErrorCode.manutencao,
    ]) {
      test(
        'restaurar_${code.name}_mantem_Autenticado_com_a_sessao_guardada',
        () async {
          await guardar(_sessao());
          meApi.onMe = () async => throw _erro(code);

          await controller().restaurar();

          final s = estado();
          expect(s, isA<Autenticado>());
          expect((s as Autenticado).sessao, _sessao());
          expect(s.me, isNull);
          expect(secure.values.containsKey(SessionStore.chaveSessao), isTrue);
          expect(log, isEmpty);
        },
      );
    }

    test('restaurar_com_erro_inesperado_nao_fica_em_AuthCarregando', () async {
      await guardar(_sessao());
      meApi.onMe = () async => throw StateError('qualquer coisa');

      await controller().restaurar();

      expect(estado(), isA<Autenticado>());
    });

    test('restaurar_com_SESSAO_INVALIDA_limpa_e_mostra_mensagem', () async {
      await guardar(_sessao());
      meApi.onMe = () async => throw _erro(AppErrorCode.sessaoInvalida);

      await controller().restaurar();

      final s = estado();
      expect(s, isA<NaoAutenticado>());
      expect(
        (s as NaoAutenticado).mensagem,
        'Sua sessão expirou. Entre novamente.',
      );
      expect(await container.read(sessionStoreProvider).load(), isNull);
      expect(log, ['limpar-caches', 'ao-encerrar']);
    });
  });

  group('entrar', () {
    test('entrar_com_sucesso_limpa_caches_antes_e_salva_a_sessao', () async {
      authApi.onLogin = () async => _sessao(access: 'novo');

      await controller().entrar(cpf: '00000000000', senha: 'senha-fake');

      expect(log, ['limpar-caches', 'salvar-sessao']);
      final s = estado();
      expect(s, isA<Autenticado>());
      expect((s as Autenticado).sessao.accessToken, 'novo');
      expect(
        (await container.read(sessionStoreProvider).load())?.accessToken,
        'novo',
      );
    });

    test('entrar_envia_cpf_senha_instalacaoId_e_aparelho', () async {
      authApi.onLogin = () async => _sessao();

      await controller().entrar(cpf: '00000000000', senha: 'senha-fake');

      final chamada = authApi.logins.single;
      expect(chamada['cpf'], '00000000000');
      expect(chamada['senha'], 'senha-fake');
      expect(
        chamada['instalacaoId'],
        await container.read(sessionStoreProvider).instalacaoId(),
      );
      expect((chamada['device']! as DeviceDescriptor).plataforma, 'Android');
    });

    test('entrar_com_deveTrocarSenha_vai_para_PrecisaTrocarSenha', () async {
      authApi.onLogin = () async => _sessao(deveTrocarSenha: true);

      await controller().entrar(cpf: '00000000000', senha: 'senha-fake');

      expect(estado(), isA<PrecisaTrocarSenha>());
      expect(log, ['limpar-caches', 'salvar-sessao']);
    });

    test(
      'entrar_com_credenciaisInvalidas_continua_NaoAutenticado_e_relanca',
      () async {
        authApi.onLogin = () async => throw _erro(
          AppErrorCode.credenciaisInvalidas,
          'CPF ou Senha incorretos',
        );

        await expectLater(
          controller().entrar(cpf: '00000000000', senha: 'errada'),
          throwsA(
            isA<AppException>()
                .having(
                  (e) => e.code,
                  'code',
                  AppErrorCode.credenciaisInvalidas,
                )
                .having((e) => e.message, 'message', 'CPF ou Senha incorretos'),
          ),
        );

        final s = estado();
        expect(s, isA<NaoAutenticado>());
        expect((s as NaoAutenticado).mensagem, 'CPF ou Senha incorretos');
        expect(log, isEmpty);
        expect(await container.read(sessionStoreProvider).load(), isNull);
      },
    );

    test('entrar_com_perfilNaoDisponivel_mostra_a_message', () async {
      authApi.onLogin = () async => throw _erro(
        AppErrorCode.perfilNaoDisponivel,
        'Acesso só para alunos e professores.',
      );

      await expectLater(
        controller().entrar(cpf: '00000000000', senha: 'senha-fake'),
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.perfilNaoDisponivel,
          ),
        ),
      );

      final s = estado() as NaoAutenticado;
      expect(s.mensagem, 'Acesso só para alunos e professores.');
    });

    test('entrar_offline_relanca_e_nao_salva_nada', () async {
      authApi.onLogin = () async => throw _erro(AppErrorCode.offline);

      await expectLater(
        controller().entrar(cpf: '00000000000', senha: 'senha-fake'),
        throwsA(isA<AppException>()),
      );

      expect(log, isEmpty);
      expect(await container.read(sessionStoreProvider).load(), isNull);
    });

    test('entrar_com_falha_ao_limpar_caches_nao_salva_a_sessao', () async {
      authApi.onLogin = () async => _sessao();
      final c = criar(limpar: () async => throw StateError('falha'));

      await expectLater(
        c
            .read(authControllerProvider.notifier)
            .entrar(cpf: '00000000000', senha: 'senha-fake'),
        throwsA(isA<AppException>()),
      );

      expect(await c.read(sessionStoreProvider).load(), isNull);
      expect(c.read(authControllerProvider), isNot(isA<Autenticado>()));
    });
  });

  group('trocarSenha', () {
    test('trocarSenha_devolve_sessao_nova_e_vai_para_Autenticado', () async {
      final antiga = _sessao(deveTrocarSenha: true);
      await guardar(antiga);
      meApi.onMe = () async => _me(deveTrocarSenha: true);
      await controller().restaurar();
      expect(estado(), isA<PrecisaTrocarSenha>());
      late List<String> recebido;
      meApi.onTrocarSenha = (a, n, c) async {
        recebido = [a, n, c];
        return _sessao(access: 'novo', refresh: 'novo-r');
      };

      await controller().trocarSenha(
        senhaAtual: 'atual-fake',
        novaSenha: 'nova-fake',
        confirmar: 'nova-fake',
      );

      expect(recebido, ['atual-fake', 'nova-fake', 'nova-fake']);
      final s = estado();
      expect(s, isA<Autenticado>());
      expect((s as Autenticado).sessao.accessToken, 'novo');
      final salva = await container.read(sessionStoreProvider).load();
      expect(salva?.refreshToken, 'novo-r');
    });

    test(
      'trocarSenha_com_requisicaoInvalida_mantem_PrecisaTrocarSenha_e_relanca',
      () async {
        await guardar(_sessao(deveTrocarSenha: true));
        meApi.onMe = () async => _me(deveTrocarSenha: true);
        await controller().restaurar();
        meApi.onTrocarSenha = (a, n, c) async => throw _erro(
          AppErrorCode.requisicaoInvalida,
          'A confirmação não confere.',
        );

        await expectLater(
          controller().trocarSenha(
            senhaAtual: 'atual-fake',
            novaSenha: 'nova-fake',
            confirmar: 'outra-fake',
          ),
          throwsA(
            isA<AppException>().having(
              (e) => e.message,
              'message',
              'A confirmação não confere.',
            ),
          ),
        );

        expect(estado(), isA<PrecisaTrocarSenha>());
        final salva = await container.read(sessionStoreProvider).load();
        expect(salva?.accessToken, 'access-1');
      },
    );
  });

  group('trocarContexto', () {
    test('trocarContexto_substitui_a_sessao_e_limpa_caches', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      log.clear();
      ContextoApp? enviado;
      meApi.onTrocarContexto = (c) async {
        enviado = c;
        return _sessao(access: 'ctx-novo', contexto: _escolaProfessor);
      };

      await controller().trocarContexto(_escolaProfessor);

      expect(enviado, _escolaProfessor);
      expect(log, ['limpar-caches', 'salvar-sessao']);
      final s = estado() as Autenticado;
      expect(s.sessao.accessToken, 'ctx-novo');
      expect(s.sessao.contextoAtual, _escolaProfessor);
      expect(s.me, isNull);
    });

    test(
      'trocarContexto_com_perfilNaoDisponivel_mantem_o_contexto_anterior',
      () async {
        await guardar(_sessao());
        meApi.onMe = () async => _me();
        await controller().restaurar();
        log.clear();
        meApi.onTrocarContexto = (c) async => throw _erro(
          AppErrorCode.perfilNaoDisponivel,
          'Contexto indisponível.',
        );

        await expectLater(
          controller().trocarContexto(_escolaProfessor),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              AppErrorCode.perfilNaoDisponivel,
            ),
          ),
        );

        final s = estado() as Autenticado;
        expect(s.sessao.contextoAtual, _escola);
        expect(s.me, isNotNull);
        expect(log, isEmpty);
        expect(
          (await container.read(sessionStoreProvider).load())?.accessToken,
          'access-1',
        );
      },
    );

    test(
      'trocarContexto_recusa_perfil_desconhecido_sem_chamar_a_API',
      () async {
        await guardar(_sessao());
        meApi.onMe = () async => _me();
        await controller().restaurar();
        meApi.chamadas.clear();

        await expectLater(
          controller().trocarContexto(
            const ContextoApp(
              instituicaoId: 7,
              nomeInstituicao: 'Escola X',
              perfil: PerfilApp.desconhecido,
            ),
          ),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              AppErrorCode.requisicaoInvalida,
            ),
          ),
        );

        expect(meApi.chamadas, isEmpty);
        expect(estado(), isA<Autenticado>());
      },
    );
  });

  group('sair e expirar', () {
    test('sair_chama_logout_limpa_sessao_e_caches', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();

      await controller().sair();

      expect(meApi.chamadas, contains('logout'));
      expect(await container.read(sessionStoreProvider).load(), isNull);
      expect(log, ['limpar-caches', 'ao-encerrar']);
      final s = estado();
      expect(s, isA<NaoAutenticado>());
      expect((s as NaoAutenticado).mensagem, isNull);
    });

    test('sair_limpa_sessao_e_caches_mesmo_se_a_chamada_falhar', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      meApi.onLogout = () async => throw _erro(AppErrorCode.offline);

      await controller().sair();

      expect(meApi.chamadas, contains('logout'));
      expect(await container.read(sessionStoreProvider).load(), isNull);
      expect(log, ['limpar-caches', 'ao-encerrar']);
      expect(estado(), isA<NaoAutenticado>());
    });

    test('sair_continua_se_um_gancho_falhar', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      final c = criar(limpar: () async => throw StateError('falha'));
      await c.read(authControllerProvider.notifier).restaurar();
      expect(c.read(authControllerProvider), isA<Autenticado>());

      await c.read(authControllerProvider.notifier).sair();

      expect(log, ['ao-encerrar']);
      expect(c.read(authControllerProvider), isA<NaoAutenticado>());
      expect(await c.read(sessionStoreProvider).load(), isNull);
    });

    test('sessaoExpirou_vai_para_NaoAutenticado_sem_chamar_a_API', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      meApi.chamadas.clear();
      log.clear();

      controller().sessaoExpirou();
      await Future<void>.delayed(Duration.zero);

      final s = estado();
      expect(s, isA<NaoAutenticado>());
      expect(
        (s as NaoAutenticado).mensagem,
        'Sua sessão expirou. Entre novamente.',
      );
      expect(meApi.chamadas, isEmpty);
      expect(log, ['limpar-caches', 'ao-encerrar']);
    });
  });

  group('senhaTrocaExigida (403 no meio da sessão)', () {
    test('de_Autenticado_vai_para_PrecisaTrocarSenha_sem_ganchos', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      expect(estado(), isA<Autenticado>());
      meApi.chamadas.clear();
      log.clear();

      await controller().senhaTrocaExigida();

      final s = estado();
      expect(s, isA<PrecisaTrocarSenha>());
      final sessao = (s as PrecisaTrocarSenha).sessao;
      expect(sessao.deveTrocarSenha, isTrue);
      expect(sessao.accessToken, 'access-1');
      // Mesmo usuário: nada de limpar cache, chamar a API ou apagar sessão.
      expect(log, isEmpty);
      expect(meApi.chamadas, isEmpty);
      expect(await container.read(sessionStoreProvider).load(), isNotNull);
    });

    test('depois_de_trocar_a_senha_volta_ao_fluxo_normal', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      await controller().senhaTrocaExigida();
      meApi.onTrocarSenha = (_, _, _) async => _sessao(access: 'access-2');

      await controller().trocarSenha(
        senhaAtual: 'a',
        novaSenha: 'b',
        confirmar: 'b',
      );

      final s = estado();
      expect(s, isA<Autenticado>());
      expect((s as Autenticado).sessao.accessToken, 'access-2');
    });

    test('ja_em_PrecisaTrocarSenha_e_no_op', () async {
      await guardar(_sessao(deveTrocarSenha: true));
      meApi.onMe = () async => _me(deveTrocarSenha: true);
      await controller().restaurar();
      expect(estado(), isA<PrecisaTrocarSenha>());
      final mudancas = <AuthState>[];
      container.listen(authControllerProvider, (_, n) => mudancas.add(n));

      await controller().senhaTrocaExigida();

      expect(mudancas, isEmpty);
    });

    test('de_NaoAutenticado_e_no_op', () async {
      await controller().restaurar();
      expect(estado(), isA<NaoAutenticado>());

      await controller().senhaTrocaExigida();

      expect(estado(), isA<NaoAutenticado>());
    });

    test('sem_sessao_guardada_e_no_op', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      await container.read(sessionStoreProvider).clear();

      await controller().senhaTrocaExigida();

      expect(estado(), isA<Autenticado>());
    });
  });

  group('falha fechada e guarda de sessão', () {
    final desconhecido = _sessao(
      contexto: const ContextoApp(
        instituicaoId: 7,
        nomeInstituicao: 'Escola X',
        perfil: PerfilApp.desconhecido,
      ),
    );

    test('trocarContexto_com_falha_ao_limpar_caches_falha_fechado', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      final c = criar(limpar: () async => throw StateError('falha'));
      final ctrl = c.read(authControllerProvider.notifier);
      await ctrl.restaurar();
      meApi.onTrocarContexto = (_) async =>
          _sessao(access: 'ctx-novo', contexto: _escolaProfessor);
      final vistos = <AuthState>[];
      c.listen(authControllerProvider, (_, n) => vistos.add(n));

      await expectLater(
        ctrl.trocarContexto(_escolaProfessor),
        throwsA(isA<AppException>()),
      );

      final s = c.read(authControllerProvider);
      expect(s, isA<NaoAutenticado>());
      expect(
        (s as NaoAutenticado).mensagem,
        'Não foi possível trocar de contexto. Entre novamente.',
      );
      expect(await c.read(sessionStoreProvider).load(), isNull);
      expect(vistos.whereType<Autenticado>(), isEmpty);
      expect(log, ['ao-encerrar']);
    });

    test(
      'trocarSenha_com_me_do_restaurar_no_meio_nao_descarta_a_sessao_nova',
      () async {
        await guardar(_sessao(deveTrocarSenha: true));
        final me = Completer<MeApp>();
        meApi.onMe = () => me.future;
        final senha = Completer<SessaoApp>();
        meApi.onTrocarSenha = (_, _, _) => senha.future;
        final restaurando = controller().restaurar();
        await Future<void>.delayed(Duration.zero);
        expect(estado(), isA<PrecisaTrocarSenha>());

        final trocando = controller().trocarSenha(
          senhaAtual: 'a',
          novaSenha: 'b',
          confirmar: 'b',
        );
        await Future<void>.delayed(Duration.zero);
        me.complete(_me(deveTrocarSenha: true));
        await restaurando;
        senha.complete(_sessao(access: 'novo'));
        await trocando;

        final s = estado();
        expect(s, isA<Autenticado>());
        expect((s as Autenticado).sessao.accessToken, 'novo');
        expect(
          (await container.read(sessionStoreProvider).load())?.accessToken,
          'novo',
        );
      },
    );

    test(
      'trocarContexto_com_me_do_restaurar_no_meio_nao_descarta_a_sessao_nova',
      () async {
        await guardar(_sessao());
        final me = Completer<MeApp>();
        meApi.onMe = () => me.future;
        final ctx = Completer<SessaoApp>();
        meApi.onTrocarContexto = (_) => ctx.future;
        final restaurando = controller().restaurar();
        await Future<void>.delayed(Duration.zero);

        final trocando = controller().trocarContexto(_escolaProfessor);
        await Future<void>.delayed(Duration.zero);
        me.complete(_me());
        await restaurando;
        ctx.complete(_sessao(access: 'ctx-novo', contexto: _escolaProfessor));
        await trocando;

        final s = estado() as Autenticado;
        expect(s.sessao.accessToken, 'ctx-novo');
        expect(
          (await container.read(sessionStoreProvider).load())?.accessToken,
          'ctx-novo',
        );
      },
    );

    test('trocarSenha_com_sessaoExpirou_no_meio_descarta_e_lanca', () async {
      await guardar(_sessao(deveTrocarSenha: true));
      meApi.onMe = () async => _me(deveTrocarSenha: true);
      await controller().restaurar();
      final senha = Completer<SessaoApp>();
      meApi.onTrocarSenha = (_, _, _) => senha.future;

      final trocando = controller().trocarSenha(
        senhaAtual: 'a',
        novaSenha: 'b',
        confirmar: 'b',
      );
      await Future<void>.delayed(Duration.zero);
      controller().sessaoExpirou();
      senha.complete(_sessao(access: 'novo'));

      await expectLater(
        trocando,
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.sessaoInvalida,
          ),
        ),
      );
      expect(estado(), isA<NaoAutenticado>());
      expect(
        (await container.read(sessionStoreProvider).load())?.accessToken,
        isNot('novo'),
      );
    });

    test('trocarContexto_com_sair_no_meio_descarta_e_lanca', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      final ctx = Completer<SessaoApp>();
      meApi.onTrocarContexto = (_) => ctx.future;

      final trocando = controller().trocarContexto(_escolaProfessor);
      await Future<void>.delayed(Duration.zero);
      await controller().sair();
      ctx.complete(_sessao(access: 'ctx-novo', contexto: _escolaProfessor));

      await expectLater(
        trocando,
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.sessaoInvalida,
          ),
        ),
      );
      expect(estado(), isA<NaoAutenticado>());
      expect(await container.read(sessionStoreProvider).load(), isNull);
    });

    test('entrar_com_perfil_desconhecido_nao_salva_e_relanca', () async {
      authApi.onLogin = () async => desconhecido;

      await expectLater(
        controller().entrar(cpf: '00000000000', senha: 'senha-fake'),
        throwsA(
          isA<AppException>().having(
            (e) => e.code,
            'code',
            AppErrorCode.perfilNaoDisponivel,
          ),
        ),
      );

      final s = estado();
      expect(s, isA<NaoAutenticado>());
      expect(
        (s as NaoAutenticado).mensagem,
        'Este perfil não está disponível no aplicativo.',
      );
      expect(await container.read(sessionStoreProvider).load(), isNull);
      expect(log, isEmpty);
    });

    test(
      'restaurar_com_perfil_desconhecido_limpa_e_vai_para_NaoAutenticado',
      () async {
        await guardar(desconhecido);

        await controller().restaurar();

        final s = estado();
        expect(s, isA<NaoAutenticado>());
        expect(
          (s as NaoAutenticado).mensagem,
          'Este perfil não está disponível no aplicativo.',
        );
        expect(await container.read(sessionStoreProvider).load(), isNull);
        expect(meApi.chamadas, isEmpty);
      },
    );
  });

  group('falhaNaRestauracao', () {
    test('de AuthCarregando vai para NaoAutenticado sem apagar a sessão', () {
      expect(estado(), isA<AuthCarregando>());
      controller().falhaNaRestauracao();
      expect(estado(), isA<NaoAutenticado>());
      expect(log, isNot(contains('limpar-caches')));
    });

    test('não derruba uma sessão já restaurada', () async {
      await guardar(_sessao());
      meApi.onMe = () async => _me();
      await controller().restaurar();
      expect(estado(), isA<Autenticado>());

      controller().falhaNaRestauracao();

      expect(estado(), isA<Autenticado>());
    });
  });

  group('com a pilha HTTP real (adapter falso)', () {
    test(
      'SESSAO_INVALIDA no me dispara sessaoExpirou uma vez e apaga a sessão',
      () async {
        final adapter = FakeHttpAdapter({
          'GET me': [
            FakeResponse.json(401, {
              'success': false,
              'code': 'SESSAO_INVALIDA',
              'message': 'x',
            }),
          ],
        });
        final c = ProviderContainer(
          overrides: [
            secureStoreProvider.overrideWithValue(secure),
            httpAdapterProvider.overrideWithValue(adapter),
            envProvider.overrideWithValue(
              'https://api.exemplo.test/api/app/v1',
            ),
            limparCachesProvider.overrideWithValue(() async {
              log.add('limpar-caches');
            }),
            aoEncerrarSessaoProvider.overrideWithValue(() async {
              log.add('ao-encerrar');
            }),
          ],
        );
        addTearDown(c.dispose);
        await c.read(sessionStoreProvider).save(_sessao());
        log.clear();

        await c.read(authControllerProvider.notifier).restaurar();

        final s = c.read(authControllerProvider);
        expect(s, isA<NaoAutenticado>());
        expect(
          (s as NaoAutenticado).mensagem,
          'Sua sessão expirou. Entre novamente.',
        );
        expect(await c.read(sessionStoreProvider).load(), isNull);
        expect(log, ['limpar-caches', 'ao-encerrar']);
        expect(adapter.calls('GET me'), 1);
      },
    );

    test('me com 200 passa pela pilha e fica Autenticado com Bearer', () async {
      final adapter = FakeHttpAdapter({
        'GET me': [
          FakeResponse.json(200, {
            'success': true,
            'data': {
              'nome': 'Nome Exemplo',
              'cpfMascarado': '***.***.***-00',
              'contextoAtual': _escola.toJson(),
              'contextosDisponiveis': [_escola.toJson()],
              'deveTrocarSenha': false,
            },
          }),
        ],
      });
      final c = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(secure),
          httpAdapterProvider.overrideWithValue(adapter),
          envProvider.overrideWithValue('https://api.exemplo.test/api/app/v1'),
        ],
      );
      addTearDown(c.dispose);
      await c.read(sessionStoreProvider).save(_sessao());

      await c.read(authControllerProvider.notifier).restaurar();

      expect(
        (c.read(authControllerProvider) as Autenticado).me?.nome,
        'Nome Exemplo',
      );
      expect(adapter.authorizationsFor('GET me'), ['Bearer access-1']);
    });
  });
}
