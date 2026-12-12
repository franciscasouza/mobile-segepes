import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/storage/session_store.dart';

import '../../support/fake_secure_store.dart';

SessaoApp sessaoExemplo({
  String access = 'access-1',
  String refresh = 'refresh-1',
}) {
  const contexto = ContextoApp(
    instituicaoId: 7,
    nomeInstituicao: 'Escola X',
    perfil: PerfilApp.aluno,
  );
  return SessaoApp(
    accessToken: access,
    accessTokenExpiraEm: DateTime.parse('2026-12-12T03:15:00Z'),
    refreshToken: refresh,
    refreshTokenExpiraEm: DateTime.parse('2027-01-11T03:00:00Z'),
    deveTrocarSenha: false,
    contextoAtual: contexto,
    contextosDisponiveis: const [contexto],
  );
}

void main() {
  late InMemorySecureStore secure;
  late SessionStore store;

  setUp(() {
    secure = InMemorySecureStore();
    store = SessionStore(secure);
  });

  group('sessão', () {
    test('load sem nada salvo devolve null', () async {
      expect(await store.load(), isNull);
    });

    test('save seguido de load devolve a mesma sessão', () async {
      final sessao = sessaoExemplo();
      await store.save(sessao);
      expect(await store.load(), sessao);
    });

    test('save substitui a sessão anterior', () async {
      await store.save(sessaoExemplo());
      final nova = sessaoExemplo(access: 'access-2', refresh: 'refresh-2');
      await store.save(nova);
      expect(await store.load(), nova);
    });

    test('clear faz load devolver null', () async {
      await store.save(sessaoExemplo());
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('a sessão é guardada como um único JSON em uma única chave', () async {
      await store.save(sessaoExemplo());
      expect(secure.values, hasLength(1));
      final texto = secure.values.values.single;
      expect(jsonDecode(texto), sessaoExemplo().toJson());
    });

    final corrompidos = <String, String>{
      'JSON inválido': '{isto nao e json',
      'texto vazio': '',
      'JSON que não é objeto': '[1, 2, 3]',
      'objeto de outra forma': '{"foo": 1}',
      'tipo errado em campo': '{"accessToken": 5}',
      'data inválida': jsonEncode({
        ...sessaoExemplo().toJson(),
        'accessTokenExpiraEm': 'ontem',
      }),
    };
    corrompidos.forEach((nome, conteudo) {
      test('load com $nome devolve null e apaga a entrada', () async {
        await store.save(sessaoExemplo());
        final chave = secure.values.keys.single;
        secure.values[chave] = conteudo;

        expect(await store.load(), isNull);
        expect(secure.values.containsKey(chave), isFalse);
        // Segunda leitura continua devolvendo null.
        expect(await store.load(), isNull);
      });
    });
  });

  group('instalacaoId', () {
    test('é estável entre chamadas e após clear', () async {
      final a = await store.instalacaoId();
      final b = await store.instalacaoId();
      await store.save(sessaoExemplo());
      await store.clear();
      final c = await store.instalacaoId();
      expect(b, a);
      expect(c, a);
    });

    test('é um UUID v4 com no máximo 64 caracteres', () async {
      final id = await store.instalacaoId();
      expect(id.length, lessThanOrEqualTo(64));
      expect(
        id,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
    });

    test('persiste entre instâncias sobre o mesmo armazenamento', () async {
      final id = await store.instalacaoId();
      expect(await SessionStore(secure).instalacaoId(), id);
    });

    test('usa o gerador injetado apenas na primeira chamada', () async {
      var chamadas = 0;
      final s = SessionStore(secure, uuidGenerator: () => 'uuid-${++chamadas}');
      expect(await s.instalacaoId(), 'uuid-1');
      expect(await s.instalacaoId(), 'uuid-1');
      expect(chamadas, 1);
    });

    test(
      'chamadas concorrentes na primeira execução geram um só valor',
      () async {
        final lento = InMemorySecureStore(
          latency: const Duration(milliseconds: 5),
        );
        var chamadas = 0;
        final s = SessionStore(
          lento,
          uuidGenerator: () => 'uuid-${++chamadas}',
        );
        final ids = await Future.wait([
          s.instalacaoId(),
          s.instalacaoId(),
          s.instalacaoId(),
        ]);
        expect(ids.toSet(), {'uuid-1'});
        expect(chamadas, 1);
        expect(lento.writeCount, 1);
      },
    );

    test('clear não remove o instalacaoId do armazenamento', () async {
      final id = await store.instalacaoId();
      await store.save(sessaoExemplo());
      await store.clear();
      expect(secure.values.values, contains(id));
    });
  });

  group('chaveBancoLocal', () {
    test('decodifica para 32 bytes', () async {
      final chave = await store.chaveBancoLocal();
      expect(base64Decode(chave), hasLength(32));
    });

    test('é estável entre chamadas, após clear e entre instâncias', () async {
      final a = await store.chaveBancoLocal();
      await store.save(sessaoExemplo());
      await store.clear();
      expect(await store.chaveBancoLocal(), a);
      expect(await SessionStore(secure).chaveBancoLocal(), a);
    });

    test('é diferente do instalacaoId e de outra instalação', () async {
      final chave = await store.chaveBancoLocal();
      expect(chave, isNot(await store.instalacaoId()));
      final outra = await SessionStore(InMemorySecureStore()).chaveBancoLocal();
      expect(outra, isNot(chave));
    });

    test('chamadas concorrentes geram um só valor', () async {
      final lento = InMemorySecureStore(
        latency: const Duration(milliseconds: 5),
      );
      final s = SessionStore(lento);
      final chaves = await Future.wait([
        s.chaveBancoLocal(),
        s.chaveBancoLocal(),
        s.chaveBancoLocal(),
      ]);
      expect(chaves.toSet(), hasLength(1));
      expect(lento.writeCount, 1);
    });
  });
}
