import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/app.dart';
import 'package:segepes_app/app_providers.dart';
import 'package:segepes_app/data/cache/cache_store.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/data/storage/session_store.dart';
import 'package:segepes_app/features/auth/trocar_senha_page.dart';
import 'package:segepes_app/features/shell/aluno_shell.dart';

import '../../support/fake_secure_store.dart';

const _contexto = <String, Object?>{
  'instituicaoId': 7,
  'nomeInstituicao': 'Escola X',
  'perfil': 'Aluno',
};

Map<String, Object?> _sessao(String access, {bool deveTrocarSenha = false}) =>
    <String, Object?>{
      'accessToken': access,
      'accessTokenExpiraEm': '2030-01-01T00:00:00Z',
      'refreshToken': 'refresh-$access',
      'refreshTokenExpiraEm': '2030-02-01T00:00:00Z',
      'deveTrocarSenha': deveTrocarSenha,
      'contextoAtual': _contexto,
      'contextosDisponiveis': [_contexto],
    };

Object? _fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync());

/// Servidor falso que responde pelo token: com `access-1` (senha pendente no
/// servidor) toda ação do aluno recebe `403 SENHA_TROCA_OBRIGATORIA`; com
/// `access-2` (depois da troca) responde normalmente.
///
/// Com [tokenAntigoExpirado], `access-1` recebe `401 NAO_AUTENTICADO` e o
/// refresh devolve `access-f`, o primeiro token com a marca de troca: só ele
/// recebe o `403` (a marca chega pela renovação).
class _AdapterPorToken implements HttpClientAdapter {
  _AdapterPorToken({this.tokenAntigoExpirado = false});

  final bool tokenAntigoExpirado;
  int trocasDeSenha = 0;
  int refreshes = 0;
  final List<String?> autorizacoes = [];

  ResponseBody _json(int status, Object? corpo) => ResponseBody.fromString(
    jsonEncode(corpo),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );

  ResponseBody _ok(Object? data) => _json(200, {'success': true, 'data': data});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final caminho = options.uri.path;
    final token = options.headers['Authorization'] as String?;
    autorizacoes.add(token);
    if (caminho.endsWith('/me')) return _ok(_fixture('me.json'));
    if (caminho.endsWith('/auth/trocar-senha')) {
      trocasDeSenha++;
      return _ok(_sessao('access-2'));
    }
    if (caminho.endsWith('/auth/refresh')) {
      refreshes++;
      return _ok(_sessao('access-f', deveTrocarSenha: true));
    }
    if (tokenAntigoExpirado && token == 'Bearer access-1') {
      return _json(401, {
        'success': false,
        'code': 'NAO_AUTENTICADO',
        'message': 'x',
      });
    }
    if (token != 'Bearer access-2') {
      return _json(403, {
        'success': false,
        'code': 'SENHA_TROCA_OBRIGATORIA',
        'message': 'É necessário trocar a senha para continuar.',
      });
    }
    if (caminho.endsWith('/aluno/turmas')) return _ok(<Object?>[]);
    if (caminho.endsWith('/aluno/boletim')) {
      return _ok(_fixture('boletim.json'));
    }
    if (caminho.endsWith('/notificacoes/nao-lidas/contagem')) {
      return _ok({'total': 0});
    }
    throw StateError('rota sem resposta: $caminho');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets(
    '403 SENHA_TROCA_OBRIGATORIA numa tela do aluno leva à troca de senha e, '
    'trocada a senha, o fluxo normal volta sem laço',
    (tester) async {
      final secure = InMemorySecureStore();
      // Sessão guardada SEM a marca de troca (o servidor passou a exigir
      // depois, por exemplo num login pelo site).
      secure.values[SessionStore.chaveSessao] = jsonEncode(
        SessaoApp.fromJson(_sessao('access-1')).toJson(),
      );
      final adapter = _AdapterPorToken();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStoreProvider.overrideWithValue(secure),
            httpAdapterProvider.overrideWithValue(adapter),
            envProvider.overrideWithValue(
              'https://api.exemplo.test/api/app/v1',
            ),
            cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
          ],
          child: const SegepesApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TrocarSenhaPage), findsOneWidget);
      expect(find.byType(AlunoShell), findsNothing);
      // A explicação aparece uma vez (a da própria tela); as telas que
      // receberam o 403 não mostram a mensagem de erro.
      expect(
        find.text('Para continuar, você precisa definir uma nova senha.'),
        findsOneWidget,
      );
      expect(
        find.text('É necessário trocar a senha para continuar.'),
        findsNothing,
      );
      // Sessão do mesmo usuário: nada foi apagado.
      expect(secure.values[SessionStore.chaveSessao], isNotNull);

      await tester.enterText(
        find.byKey(const ValueKey('campo-senha-atual')),
        'senha-antiga',
      );
      await tester.enterText(
        find.byKey(const ValueKey('campo-nova-senha')),
        'senha-nova-1',
      );
      await tester.enterText(
        find.byKey(const ValueKey('campo-confirmar-senha')),
        'senha-nova-1',
      );
      await tester.tap(find.byKey(const ValueKey('botao-trocar-senha')));
      await tester.pumpAndSettle();

      expect(find.byType(TrocarSenhaPage), findsNothing);
      expect(find.byType(AlunoShell), findsOneWidget);
      expect(adapter.trocasDeSenha, 1);
      expect(adapter.autorizacoes.last, 'Bearer access-2');
    },
  );

  testWidgets(
    '403 recebido só na repetição depois do refresh também leva à troca de '
    'senha (sem tela em branco)',
    (tester) async {
      final secure = InMemorySecureStore();
      secure.values[SessionStore.chaveSessao] = jsonEncode(
        SessaoApp.fromJson(_sessao('access-1')).toJson(),
      );
      final adapter = _AdapterPorToken(tokenAntigoExpirado: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStoreProvider.overrideWithValue(secure),
            httpAdapterProvider.overrideWithValue(adapter),
            envProvider.overrideWithValue(
              'https://api.exemplo.test/api/app/v1',
            ),
            cacheStoreProvider.overrideWithValue(InMemoryCacheStore()),
          ],
          child: const SegepesApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.refreshes, 1);
      expect(find.byType(TrocarSenhaPage), findsOneWidget);
      expect(find.byType(AlunoShell), findsNothing);
      expect(
        find.text('Para continuar, você precisa definir uma nova senha.'),
        findsOneWidget,
      );
    },
  );
}
