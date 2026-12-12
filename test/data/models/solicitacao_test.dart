import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/solicitacao.dart';

Map<String, dynamic> fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('SolicitacaoDetalhe', () {
    late SolicitacaoDetalhe d;
    setUp(
      () =>
          d = SolicitacaoDetalhe.fromJson(fixture('solicitacao_detalhe.json')),
    );

    test('lê os campos do guia', () {
      expect(d.id, 9001);
      expect(d.protocolo, '20261201-9001');
      expect(d.tipo, 'DeclaracaoEspecial');
      expect(d.status, 'Pronto');
      expect(
        d.descricao,
        'Declaração de matrícula para apresentar no estágio.',
      );
      expect(d.finalidade, 'Estágio');
      expect(d.resposta, 'Documento disponível para download.');
      expect(d.podeCancelar, isFalse);
      expect(d.podeEnviarMensagem, isTrue);
      expect(d.temArquivo, isTrue);
    });

    test('datas com -03:00 são o instante correto', () {
      expect(d.criadaEm, DateTime.utc(2026, 12, 1, 13, 15));
      expect(d.previstaPara, DateTime.utc(2026, 12, 8, 3));
    });

    test('2 mensagens, autores preservados, da mais antiga à mais nova', () {
      expect(d.mensagens, hasLength(2));
      expect(d.mensagens[0].autor, 'Secretaria');
      expect(d.mensagens[0].texto, 'Pode retirar o documento no app.');
      expect(d.mensagens[0].em, DateTime.utc(2026, 12, 5, 17, 2));
      expect(d.mensagens[1].autor, 'Você');
      expect(d.mensagens[1].texto, 'Obrigado!');
    });

    test('opcionais ausentes ou nulos são aceitos', () {
      final j = fixture('solicitacao_detalhe.json')
        ..remove('finalidade')
        ..['resposta'] = null
        ..['previstaPara'] = null
        ..['mensagens'] = <dynamic>[];
      final x = SolicitacaoDetalhe.fromJson(j);
      expect(x.finalidade, isNull);
      expect(x.resposta, isNull);
      expect(x.previstaPara, isNull);
      expect(x.mensagens, isEmpty);
    });

    test('previstaPara malformado (opcional) vira nulo', () {
      final j = fixture('solicitacao_detalhe.json')..['previstaPara'] = 'x';
      expect(SolicitacaoDetalhe.fromJson(j).previstaPara, isNull);
    });

    test('toString não expõe descrição nem mensagens', () {
      expect(d.toString(), isNot(contains('Declaração de matrícula')));
      expect(d.mensagens.first.toString(), isNot(contains('retirar')));
    });
  });

  group('SolicitacaoResumo', () {
    test('lê campos e atualizadaEm nulo', () {
      final r = SolicitacaoResumo.fromJson({
        'id': 9001,
        'protocolo': '20261201-9001',
        'tipo': 'Outros',
        'status': 'Pendente',
        'criadaEm': '2026-12-01T10:15:00-03:00',
        'atualizadaEm': null,
      });
      expect(r.id, 9001);
      expect(r.tipo, 'Outros');
      expect(r.status, 'Pendente');
      expect(r.criadaEm, DateTime.utc(2026, 12, 1, 13, 15));
      expect(r.atualizadaEm, isNull);
    });

    test('atualizadaEm com offset é lido', () {
      final r = SolicitacaoResumo.fromJson({
        'id': 1,
        'protocolo': 'P',
        'tipo': 'Outros',
        'status': 'EmAnalise',
        'criadaEm': '2026-12-01T10:15:00-03:00',
        'atualizadaEm': '2026-12-02T10:15:00-03:00',
      });
      expect(r.atualizadaEm, DateTime.utc(2026, 12, 2, 13, 15));
    });
  });

  group('TipoDocumento', () {
    test('lê campos; descricao e prazo nulos aceitos', () {
      final t = TipoDocumento.fromJson({
        'id': 3,
        'nome': 'Declaração Exemplo',
        'descricao': null,
        'exigeAnexoAluno': true,
        'prazoDiasPadrao': null,
      });
      expect(t.id, 3);
      expect(t.nome, 'Declaração Exemplo');
      expect(t.descricao, isNull);
      expect(t.exigeAnexoAluno, isTrue);
      expect(t.prazoDiasPadrao, isNull);
    });

    test('prazo presente', () {
      final t = TipoDocumento.fromJson({
        'id': 4,
        'nome': 'N',
        'descricao': 'D',
        'exigeAnexoAluno': false,
        'prazoDiasPadrao': 5,
      });
      expect(t.prazoDiasPadrao, 5);
      expect(t.descricao, 'D');
    });
  });

  group('NovaSolicitacao', () {
    test('toJson omite campos nulos', () {
      final j = const NovaSolicitacao(descricao: 'Preciso de X').toJson();
      expect(j, {'descricao': 'Preciso de X'});
      expect(j.values, everyElement(isNotNull));
    });

    test('toJson inclui os campos presentes', () {
      final j = const NovaSolicitacao(
        tipo: 'Outros',
        descricao: 'D',
        finalidade: 'F',
        alunoTurmaId: 1201,
        tipoDocumentoSolicitacaoId: 3,
      ).toJson();
      expect(j, {
        'tipo': 'Outros',
        'descricao': 'D',
        'finalidade': 'F',
        'alunoTurmaId': 1201,
        'tipoDocumentoSolicitacaoId': 3,
      });
    });
  });

  group('rótulos', () {
    test('status conhecidos em pt-BR', () {
      expect(rotuloStatus('Pendente'), 'Pendente');
      expect(rotuloStatus('EmAnalise'), 'Em análise');
      expect(rotuloStatus('AguardandoComplemento'), 'Aguardando complemento');
      expect(rotuloStatus('EmProducao'), 'Em produção');
      expect(rotuloStatus('Pronto'), 'Pronto');
      expect(rotuloStatus('Concluida'), 'Concluída');
      expect(rotuloStatus('Cancelada'), 'Cancelada');
    });

    test('status desconhecido devolve o próprio texto', () {
      expect(rotuloStatus('StatusFuturo'), 'StatusFuturo');
      expect(rotuloStatus(''), '');
    });

    test('tipos conhecidos e fallback', () {
      expect(
        rotuloTipoSolicitacao('SegundaViaDeclaracao'),
        'Segunda via de declaração',
      );
      expect(rotuloTipoSolicitacao('RevisaoNota'), 'Revisão de nota');
      expect(rotuloTipoSolicitacao('Outros'), 'Outros');
      expect(rotuloTipoSolicitacao('TipoFuturo'), 'TipoFuturo');
    });
  });
}
