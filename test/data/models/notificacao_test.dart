import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/data/models/dispositivo.dart';
import 'package:segepes_app/data/models/notificacao.dart';

Object fixture(String nome) =>
    jsonDecode(File('test/fixtures/$nome').readAsStringSync()) as Object;

void main() {
  group('Notificacao', () {
    test('data é horário de parede, sem conversão', () {
      final p = NotificacoesPagina.fromJson(
        fixture('notificacoes.json') as Map<String, dynamic>,
      );
      final n = p.itens.first;
      expect(n.id, 42);
      expect(n.titulo, 'Nota lançada');
      expect(n.lida, isFalse);
      expect(n.tipo, 'Info');
      expect(n.data.hour, 21);
      expect(n.data.minute, 30);
      expect(n.data.day, 11);
      expect(n.data.isUtc, isFalse);
      expect(n.entidadeRelacionadaId, 123);
      expect(n.entidadeRelacionadaTipo, 'Nota');
    });

    test('entidade relacionada nula é aceita', () {
      final p = NotificacoesPagina.fromJson(
        fixture('notificacoes.json') as Map<String, dynamic>,
      );
      final n = p.itens[1];
      expect(n.lida, isTrue);
      expect(n.entidadeRelacionadaId, isNull);
      expect(n.entidadeRelacionadaTipo, isNull);
      expect(n.data.hour, 8);
      expect(n.data.minute, 5);
    });

    test('data com deslocamento por engano não é convertida', () {
      final n = Notificacao.fromJson({
        'id': 1,
        'titulo': 't',
        'mensagem': 'm',
        'data': '2026-12-11T21:30:00-03:00',
        'lida': false,
        'tipo': 'Info',
      });
      expect(n.data.hour, 21);
      expect(n.data.minute, 30);
    });

    test('tipo desconhecido é preservado como texto', () {
      final n = Notificacao.fromJson({
        'id': 1,
        'titulo': 't',
        'mensagem': 'm',
        'data': '2026-12-11T21:30:00',
        'lida': false,
        'tipo': 'TipoNovo',
      });
      expect(n.tipo, 'TipoNovo');
    });
  });

  group('NotificacoesPagina', () {
    test('proximoAntesDeId presente', () {
      final p = NotificacoesPagina.fromJson(
        fixture('notificacoes.json') as Map<String, dynamic>,
      );
      expect(p.itens, hasLength(2));
      expect(p.proximoAntesDeId, 41);
    });

    test('proximoAntesDeId nulo e lista vazia', () {
      final p = NotificacoesPagina.fromJson(
        fixture('notificacoes_fim.json') as Map<String, dynamic>,
      );
      expect(p.itens, isEmpty);
      expect(p.proximoAntesDeId, isNull);
    });
  });

  group('Dispositivo', () {
    test('fromJson do guia', () {
      final l = (fixture('devices.json') as List<dynamic>)
          .map((e) => Dispositivo.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(l[0].id, 1);
      expect(l[0].plataforma, 'Android');
      expect(l[0].modelo, 'Modelo X');
      expect(l[0].versaoApp, '1.0.0');
      expect(l[0].ultimoAcessoEm, DateTime.utc(2026, 12, 12, 3));
      expect(l[0].ehEsteDispositivo, isTrue);
      expect(l[1].modelo, isNull);
      expect(l[1].versaoApp, isNull);
      expect(l[1].ultimoAcessoEm, isNull);
      expect(l[1].ehEsteDispositivo, isFalse);
    });

    test('ultimoAcessoEm malformado vira nulo sem derrubar o modelo', () {
      final d = Dispositivo.fromJson({
        'id': 3,
        'plataforma': 'Android',
        'ultimoAcessoEm': 'lixo',
        'ehEsteDispositivo': false,
      });
      expect(d.ultimoAcessoEm, isNull);
      expect(d.id, 3);
    });
  });

  group('PreferenciaPush', () {
    test('fromJson', () {
      final l = (fixture('preferencias_push.json') as List<dynamic>)
          .map((e) => PreferenciaPush.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(l.map((p) => p.tipo), [
        'SolicitacaoAtualizada',
        'NotaLancada',
        'AvisoInstitucional',
      ]);
      expect(l.map((p) => p.ativo), [true, false, true]);
    });
  });
}
