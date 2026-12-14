import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/sessao.dart';
import 'package:segepes_app/features/auth/auth_controller.dart';
import 'package:segepes_app/features/shell/router.dart';

import '../../support/fake_auth_controller.dart';

void main() {
  const naoAutenticado = NaoAutenticado();
  final precisaTrocar = PrecisaTrocarSenha(
    sessaoDeTeste(deveTrocarSenha: true),
  );
  final aluno = Autenticado(sessaoDeTeste());
  final professor = Autenticado(sessaoDeTeste(perfil: PerfilApp.professor));
  final desconhecido = Autenticado(
    sessaoDeTeste(perfil: PerfilApp.desconhecido),
  );

  group('redirecionar', () {
    test('AuthCarregando vai para /carregando de qualquer rota', () {
      expect(
        redirecionar(const AuthCarregando(), '/aluno/boletim'),
        '/carregando',
      );
      expect(redirecionar(const AuthCarregando(), '/login'), '/carregando');
      expect(redirecionar(const AuthCarregando(), '/carregando'), isNull);
    });

    test('NaoAutenticado vai para /login', () {
      expect(redirecionar(naoAutenticado, '/aluno/boletim'), '/login');
      expect(redirecionar(naoAutenticado, '/carregando'), '/login');
      expect(redirecionar(naoAutenticado, '/trocar-senha'), '/login');
    });

    test('NaoAutenticado já em /login fica', () {
      expect(redirecionar(naoAutenticado, '/login'), isNull);
    });

    test('PrecisaTrocarSenha bloqueia tudo menos /trocar-senha', () {
      expect(redirecionar(precisaTrocar, '/aluno/boletim'), '/trocar-senha');
      expect(redirecionar(precisaTrocar, '/conta'), '/trocar-senha');
      expect(redirecionar(precisaTrocar, '/login'), '/trocar-senha');
      expect(redirecionar(precisaTrocar, '/carregando'), '/trocar-senha');
      expect(redirecionar(precisaTrocar, '/trocar-senha'), isNull);
    });

    test('Autenticado(aluno) sai de /login, /trocar-senha e /carregando', () {
      expect(redirecionar(aluno, '/login'), '/aluno/boletim');
      expect(redirecionar(aluno, '/trocar-senha'), '/aluno/boletim');
      expect(redirecionar(aluno, '/carregando'), '/aluno/boletim');
    });

    test('Autenticado(aluno) permanece nas rotas do aluno', () {
      expect(redirecionar(aluno, '/aluno/boletim'), isNull);
      expect(redirecionar(aluno, '/aluno/solicitacoes/nova'), isNull);
      expect(redirecionar(aluno, '/aluno/disciplinas/3/conteudos'), isNull);
      expect(redirecionar(aluno, '/notificacoes'), isNull);
      expect(redirecionar(aluno, '/conta'), isNull);
    });

    test('Autenticado(aluno) em /professor volta ao boletim', () {
      expect(redirecionar(aluno, '/professor'), '/aluno/boletim');
    });

    test('Autenticado(professor) vai para /professor', () {
      expect(redirecionar(professor, '/aluno/boletim'), '/professor');
      expect(redirecionar(professor, '/login'), '/professor');
      expect(redirecionar(professor, '/carregando'), '/professor');
      expect(redirecionar(professor, '/professor'), isNull);
    });

    test('professor navega nas rotas dele e nas comuns', () {
      for (final r in [
        '/professor/turmas',
        '/professor/disciplinas/301',
        '/professor/disciplinas/301/aulas/7001',
        '/professor/disciplinas/301/avaliacoes/4001',
        '/notificacoes',
        '/conta',
      ]) {
        expect(redirecionar(professor, r), isNull, reason: r);
      }
      // Prefixo parecido não conta como rota do professor.
      expect(redirecionar(professor, '/professores'), '/professor');
    });

    test('rotas profundas também redirecionam', () {
      const profundas = ['/aluno/carteirinha', '/aluno/solicitacoes/12'];
      for (final r in profundas) {
        expect(
          redirecionar(const AuthCarregando(), r),
          '/carregando',
          reason: r,
        );
        expect(redirecionar(naoAutenticado, r), '/login', reason: r);
        expect(redirecionar(precisaTrocar, r), '/trocar-senha', reason: r);
        expect(redirecionar(professor, r), '/professor', reason: r);
        expect(redirecionar(aluno, r), isNull, reason: r);
      }
    });

    test('perfil desconhecido volta ao /login (ramo defensivo)', () {
      expect(redirecionar(desconhecido, '/aluno/boletim'), '/login');
      expect(redirecionar(desconhecido, '/professor'), '/login');
      expect(redirecionar(desconhecido, '/login'), isNull);
    });
  });
}
