import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/sessao.dart';

Map<String, dynamic> fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('PerfilApp', () {
    test('parse tolerante, caixa ignorada', () {
      expect(PerfilApp.parse('Aluno'), PerfilApp.aluno);
      expect(PerfilApp.parse('professor'), PerfilApp.professor);
      expect(PerfilApp.parse(' PROFESSOR '), PerfilApp.professor);
      expect(PerfilApp.parse('Responsavel'), PerfilApp.desconhecido);
      expect(PerfilApp.parse(null), PerfilApp.desconhecido);
      expect(PerfilApp.parse(''), PerfilApp.desconhecido);
    });

    test('rotulo', () {
      expect(PerfilApp.aluno.rotulo, 'Aluno');
      expect(PerfilApp.professor.rotulo, 'Professor');
      expect(PerfilApp.desconhecido.rotulo, isNotEmpty);
    });
  });

  group('ContextoApp', () {
    test('toJson emite perfil como Aluno/Professor', () {
      const a = ContextoApp(
        instituicaoId: 7,
        nomeInstituicao: 'Escola X',
        perfil: PerfilApp.aluno,
      );
      const p = ContextoApp(
        instituicaoId: 7,
        nomeInstituicao: 'Escola X',
        perfil: PerfilApp.professor,
      );
      expect(a.toJson(), {
        'instituicaoId': 7,
        'nomeInstituicao': 'Escola X',
        'perfil': 'Aluno',
      });
      expect(p.toJson()['perfil'], 'Professor');
    });

    test('igualdade e hashCode por valor', () {
      const a = ContextoApp(
        instituicaoId: 7,
        nomeInstituicao: 'Escola X',
        perfil: PerfilApp.aluno,
      );
      final b = ContextoApp.fromJson(a.toJson());
      expect(b, a);
      expect(b.hashCode, a.hashCode);
      expect(
        a ==
            const ContextoApp(
              instituicaoId: 8,
              nomeInstituicao: 'Escola X',
              perfil: PerfilApp.aluno,
            ),
        isFalse,
      );
    });

    test('perfil desconhecido não lança', () {
      final c = ContextoApp.fromJson({
        'instituicaoId': 7,
        'nomeInstituicao': 'Escola X',
        'perfil': 'Responsavel',
      });
      expect(c.perfil, PerfilApp.desconhecido);
    });
  });

  group('SessaoApp', () {
    test('fromJson lê o exemplo do guia', () {
      final s = SessaoApp.fromJson(fixture('sessao_app.json'));
      expect(s.accessToken, '...');
      expect(s.refreshToken, '...');
      expect(s.deveTrocarSenha, isFalse);
      expect(s.accessTokenExpiraEm, DateTime.utc(2026, 12, 12, 3, 15));
      expect(s.refreshTokenExpiraEm, DateTime.utc(2027, 1, 11, 3));
      expect(s.accessTokenExpiraEm.isUtc, isTrue);
      expect(s.contextoAtual.instituicaoId, 7);
      expect(s.contextoAtual.nomeInstituicao, 'Escola X');
      expect(s.contextoAtual.perfil, PerfilApp.professor);
      expect(s.contextosDisponiveis, hasLength(2));
      expect(s.contextosDisponiveis[1].perfil, PerfilApp.aluno);
    });

    test('toJson/fromJson simétricos', () {
      final s = SessaoApp.fromJson(fixture('sessao_app.json'));
      final json = s.toJson();
      // Passa por texto, como no SessionStore.
      final volta = SessaoApp.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(volta, s);
      expect(volta.hashCode, s.hashCode);
      expect(volta.accessToken, s.accessToken);
      expect(volta.refreshToken, s.refreshToken);
      expect(volta.accessTokenExpiraEm, s.accessTokenExpiraEm);
      expect(volta.refreshTokenExpiraEm, s.refreshTokenExpiraEm);
      expect(volta.deveTrocarSenha, s.deveTrocarSenha);
      expect(volta.contextoAtual, s.contextoAtual);
      expect(volta.contextosDisponiveis, s.contextosDisponiveis);
    });

    test('perfil Responsavel vira desconhecido sem lançar', () {
      final json = fixture('sessao_app.json');
      (json['contextosDisponiveis'] as List<dynamic>).add({
        'instituicaoId': 9,
        'nomeInstituicao': 'Escola Y',
        'perfil': 'Responsavel',
      });
      final s = SessaoApp.fromJson(json);
      expect(s.contextosDisponiveis, hasLength(3));
      expect(s.contextosDisponiveis.last.perfil, PerfilApp.desconhecido);
    });

    test('sessões diferentes não são iguais', () {
      final a = SessaoApp.fromJson(fixture('sessao_app.json'));
      final json = fixture('sessao_app.json')..['deveTrocarSenha'] = true;
      expect(SessaoApp.fromJson(json), isNot(a));
    });

    test('lista de contextos é imutável', () {
      final s = SessaoApp.fromJson(fixture('sessao_app.json'));
      expect(
        () => s.contextosDisponiveis.add(s.contextoAtual),
        throwsUnsupportedError,
      );
    });
  });

  group('MeApp', () {
    test('fromJson', () {
      final m = MeApp.fromJson(fixture('me.json'));
      expect(m.nome, 'Nome Exemplo');
      expect(m.cpfMascarado, '***.***.***-00');
      expect(m.deveTrocarSenha, isFalse);
      expect(m.contextoAtual.perfil, PerfilApp.aluno);
      expect(m.contextosDisponiveis, hasLength(2));
    });
  });
}
