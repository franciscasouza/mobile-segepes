import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/notificacoes/notificacoes_providers.dart';
import 'package:segepes_app/push/push_coordinator.dart';
import 'package:segepes_app/push/push_service.dart';

import '../support/fake_auth_controller.dart';
import '../support/fake_push_service.dart';
import '../support/notificacoes_harness.dart';

class _Cena {
  _Cena(AuthState inicial)
    : auth = FakeAuthController(inicial),
      push = FakePushService(),
      repo = _RepoDeToken() {
    container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        pushServiceProvider.overrideWithValue(push),
        notificacoesRepositoryProvider.overrideWithValue(repo),
        pushNavegadorProvider.overrideWithValue(rotas.add),
      ],
    );
    addTearDown(container.dispose);
  }

  final FakeAuthController auth;
  final FakePushService push;
  final _RepoDeToken repo;
  final List<String> rotas = [];
  late final ProviderContainer container;

  /// Sobe o coordenador e deixa tudo que for assíncrono terminar.
  Future<void> iniciar() async {
    container.read(authControllerProvider); // estado inicial
    container.read(pushCoordinatorProvider);
    await pumpEventQueue();
  }

  Future<void> mudar(AuthState novo) async {
    auth.definir(novo);
    await pumpEventQueue();
  }
}

/// Repositório que só registra o envio do token (e pode falhar).
class _RepoDeToken extends FakeNotificacoesRepository {
  final List<String?> tokens = [];
  Object? erroNoEnvio;

  @override
  Future<void> definirPushToken(String? token) async {
    tokens.add(token);
    if (erroNoEnvio != null) throw erroNoEnvio!;
  }
}

Autenticado _autenticado() => Autenticado(sessaoDeTeste());

void main() {
  group('PushRecebido.deData', () {
    test('lê tipo e notificacaoId numéricos', () {
      final p = PushRecebido.deData({'tipo': '2', 'notificacaoId': '15'});
      expect(p.tipo, '2');
      expect(p.notificacaoId, 15);
    });

    test('tipo não numérico e notificacaoId ausente não lançam', () {
      final p = PushRecebido.deData({'tipo': 'abc'});
      expect(p.tipo, 'abc');
      expect(p.notificacaoId, isNull);
    });

    test('notificacaoId não numérico vira null', () {
      expect(
        PushRecebido.deData({'notificacaoId': 'x1'}).notificacaoId,
        isNull,
      );
    });

    test('data vazia ou com tipos estranhos não lança', () {
      expect(PushRecebido.deData(const {}).tipo, isNull);
      final p = PushRecebido.deData({'tipo': 3, 'notificacaoId': 7});
      expect(p.tipo, '3');
      expect(p.notificacaoId, 7);
      expect(PushRecebido.deData({'tipo': null}).tipo, isNull);
    });
  });

  group('NoopPushService', () {
    test('não faz nada e não lança', () async {
      final s = NoopPushService();
      await s.iniciar();
      expect(await s.obterToken(), isNull);
      await s.apagarToken();
      expect(await s.tokenRenovado.isEmpty, isTrue);
      expect(await s.aoTocar.isEmpty, isTrue);
      expect(await s.emPrimeiroPlano.isEmpty, isTrue);
    });
  });

  group('PushCoordinator', () {
    test('o serviço é iniciado uma vez', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      expect(c.push.iniciarChamadas, 1);
    });

    test('falha ao iniciar o serviço não lança nem impede o envio', () async {
      final c = _Cena(const AuthCarregando());
      c.push.erro = StateError('sem firebase');
      await c.iniciar();
      await c.mudar(_autenticado());
      // obterToken também lança: nada é enviado, nada quebra.
      expect(c.repo.tokens, isEmpty);
      expect(c.container.read(authControllerProvider), isA<Autenticado>());
    });

    test('autenticar envia o token uma vez só', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      await c.mudar(_autenticado());
      // `restaurar` troca Autenticado(sessao) por Autenticado(sessao, me).
      await c.mudar(Autenticado(sessaoDeTeste()));
      expect(c.repo.tokens, ['token-1']);
    });

    test('já autenticado ao iniciar também envia', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      expect(c.repo.tokens, ['token-1']);
    });

    test('sem token ainda não envia nada', () async {
      final c = _Cena(const AuthCarregando());
      c.push.tokenAtual = null;
      await c.iniciar();
      await c.mudar(_autenticado());
      expect(c.repo.tokens, isEmpty);
    });

    test('token renovado envia o novo', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.push.renovarToken('token-2');
      await pumpEventQueue();
      expect(c.repo.tokens, ['token-1', 'token-2']);
    });

    test('token renovado fora da sessão não envia', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      await c.mudar(const NaoAutenticado());
      c.push.renovarToken('token-2');
      await pumpEventQueue();
      expect(c.repo.tokens, isEmpty);
    });

    test('PrecisaTrocarSenha não envia e envia depois da troca', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      await c.mudar(PrecisaTrocarSenha(sessaoDeTeste(deveTrocarSenha: true)));
      c.push.renovarToken('token-2');
      await pumpEventQueue();
      expect(c.repo.tokens, isEmpty);

      await c.mudar(_autenticado());
      expect(c.repo.tokens, ['token-1']);
    });

    test('falha ao enviar não derruba a sessão e repete no próximo '
        'Autenticado', () async {
      final c = _Cena(const AuthCarregando());
      c.repo.erroNoEnvio = const AppException(
        code: AppErrorCode.offline,
        message: 'Sem conexão.',
      );
      await c.iniciar();
      await c.mudar(_autenticado());
      expect(c.repo.tokens, ['token-1']);
      expect(c.container.read(authControllerProvider), isA<Autenticado>());

      c.repo.erroNoEnvio = null;
      await c.mudar(Autenticado(sessaoDeTeste()));
      expect(c.repo.tokens, ['token-1', 'token-1']);

      // Enviado com sucesso: outra atualização do estado não repete.
      await c.mudar(Autenticado(sessaoDeTeste()));
      expect(c.repo.tokens, ['token-1', 'token-1']);
    });

    test('falha ao enviar repete na renovação do token', () async {
      final c = _Cena(const AuthCarregando());
      c.repo.erroNoEnvio = StateError('falhou');
      await c.iniciar();
      await c.mudar(_autenticado());
      c.repo.erroNoEnvio = null;
      c.push.renovarToken('token-2');
      await pumpEventQueue();
      expect(c.repo.tokens, ['token-1', 'token-2']);
    });

    test('NaoAutenticado apaga só o token local e não chama a API', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      expect(c.repo.tokens, ['token-1']);

      await c.mudar(const NaoAutenticado(mensagem: 'Sua sessão expirou.'));
      expect(c.push.apagarTokenChamadas, 1);
      expect(c.repo.tokens, ['token-1']); // nenhuma chamada nova (nem null)
    });

    test('novo login depois de sair envia de novo', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      await c.mudar(const NaoAutenticado());
      c.push.tokenAtual = 'token-novo';
      await c.mudar(_autenticado());
      expect(c.repo.tokens, ['token-1', 'token-novo']);
    });

    test('falha ao apagar o token local não lança', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.push.erro = StateError('x');
      await c.mudar(const NaoAutenticado());
      expect(c.container.read(authControllerProvider), isA<NaoAutenticado>());
    });

    test('em primeiro plano recarrega a contagem de não lidas', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.container.listen(notificacoesNaoLidasProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.repo.contagemChamadas, 1);

      c.push.receberEmPrimeiroPlano(const PushRecebido());
      await pumpEventQueue();
      expect(c.repo.contagemChamadas, 2);
    });

    test('em primeiro plano sem sessão não recarrega nada', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      await c.mudar(const NaoAutenticado());
      c.push.receberEmPrimeiroPlano(const PushRecebido());
      await pumpEventQueue();
      expect(c.repo.contagemChamadas, 0);
    });

    test('tocar leva para /notificacoes (autenticado)', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.push.tocar(const PushRecebido(tipo: '1', notificacaoId: 9));
      await pumpEventQueue();
      expect(c.rotas, ['/notificacoes']);
    });

    test('tocar com payload vazio ou estranho também navega', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.push.tocar(PushRecebido.deData({'tipo': 'abc'}));
      await pumpEventQueue();
      expect(c.rotas, ['/notificacoes']);
    });

    test('tocar sem sessão ou na troca de senha não navega', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      await c.mudar(const NaoAutenticado());
      c.push.tocar(const PushRecebido());
      await c.mudar(PrecisaTrocarSenha(sessaoDeTeste(deveTrocarSenha: true)));
      c.push.tocar(const PushRecebido());
      await pumpEventQueue();
      expect(c.rotas, isEmpty);
    });

    test('toque na abertura a frio espera a sessão ser restaurada', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      c.push.tocar(const PushRecebido(tipo: '2'));
      await pumpEventQueue();
      expect(c.rotas, isEmpty);

      await c.mudar(_autenticado());
      expect(c.rotas, ['/notificacoes']);

      // Só uma vez.
      await c.mudar(Autenticado(sessaoDeTeste()));
      expect(c.rotas, ['/notificacoes']);
    });

    test('toque a frio descartado se a sessão não existir', () async {
      final c = _Cena(const AuthCarregando());
      await c.iniciar();
      c.push.tocar(const PushRecebido());
      await c.mudar(const NaoAutenticado());
      await c.mudar(_autenticado());
      expect(c.rotas, isEmpty);
    });

    test('dispose cancela as assinaturas', () async {
      final c = _Cena(_autenticado());
      await c.iniciar();
      c.container.dispose();
      c.push.renovarToken('token-2');
      c.push.tocar(const PushRecebido());
      await pumpEventQueue();
      expect(c.repo.tokens, ['token-1']);
      expect(c.rotas, isEmpty);
    });
  });
}
