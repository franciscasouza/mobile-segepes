import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:segepes_app/core/format/formatters.dart';

String dois(int n) => n.toString().padLeft(2, '0');

String esperado(DateTime d) {
  final l = d.toLocal();
  return '${dois(l.day)}/${dois(l.month)}/${l.year} ${dois(l.hour)}:${dois(l.minute)}';
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
  });

  group('formatarNumero', () {
    test('nulo vira travessão', () {
      expect(formatarNumero(null), '—');
    });

    test('vírgula decimal pt-BR', () {
      expect(formatarNumero(143.5), '143,5');
    });

    test('zero real é zero, só nulo vira travessão', () {
      expect(formatarNumero(0), '0,0');
      expect(formatarNumero(0.0), '0,0');
    });

    test('casas configuráveis', () {
      expect(formatarNumero(7, casas: 0), '7');
      expect(formatarNumero(7.256, casas: 2), '7,26');
    });

    test('milhar com ponto', () {
      expect(formatarNumero(1234.5), '1.234,5');
    });

    test('NaN e infinito viram travessão (nunca "NaN")', () {
      expect(formatarNumero(double.nan), '—');
      expect(formatarNumero(double.infinity), '—');
    });

    test('negativo que arredonda a zero não mostra sinal', () {
      expect(formatarNumero(-0.01), '0,0');
    });
  });

  group('formatarPercentual', () {
    test('nulo vira travessão', () {
      expect(formatarPercentual(null), '—');
    });

    test('exibe como chegou, com vírgula e %', () {
      expect(formatarPercentual(87.5), '87,5%');
      expect(formatarPercentual(0), '0,0%');
    });
  });

  group('datas', () {
    test('formatarDataHora usa o fuso local (entrada local)', () {
      final d = DateTime(2026, 12, 5, 9, 7);
      expect(formatarDataHora(d), esperado(d));
      expect(formatarDataHora(d), '05/12/2026 09:07');
    });

    test('formatarDataHora converte UTC para o horário local do aparelho', () {
      final d = DateTime.utc(2026, 12, 12, 13, 20);
      expect(formatarDataHora(d), esperado(d));
    });

    test('formatarDataHora de texto com offset exibe o instante local', () {
      final d = parseInstante('2026-12-12T10:20:00-03:00');
      expect(formatarDataHora(d), esperado(DateTime.utc(2026, 12, 12, 13, 20)));
    });

    test('formatarData: dd/MM/yyyy', () {
      expect(formatarData(DateTime(2026, 1, 9)), '09/01/2026');
    });

    test('formatarData de data pura (yyyy-MM-dd) não desloca o dia', () {
      expect(formatarData(DateTime.parse('2026-12-12')), '12/12/2026');
    });

    test('formatarData de instante UTC usa o dia local', () {
      final d = DateTime.utc(2026, 12, 12, 13, 20);
      final l = d.toLocal();
      expect(formatarData(d), '${dois(l.day)}/${dois(l.month)}/${l.year}');
    });
  });

  group('diaDaSemana', () {
    test('0 = Domingo ... 6 = Sábado', () {
      expect(diaDaSemana(0), 'Domingo');
      expect(diaDaSemana(1), 'Segunda-feira');
      expect(diaDaSemana(2), 'Terça-feira');
      expect(diaDaSemana(3), 'Quarta-feira');
      expect(diaDaSemana(4), 'Quinta-feira');
      expect(diaDaSemana(5), 'Sexta-feira');
      expect(diaDaSemana(6), 'Sábado');
    });

    test('fora de 0..6 não quebra: travessão', () {
      expect(diaDaSemana(-1), '—');
      expect(diaDaSemana(7), '—');
    });
  });

  group('parseInstante', () {
    test('+00:00 e -03:00 são o mesmo instante', () {
      final a = parseInstante('2026-12-12T13:20:00+00:00');
      final b = parseInstante('2026-12-12T10:20:00-03:00');
      expect(a.isAtSameMomentAs(b), isTrue);
    });

    test('com offset devolve UTC', () {
      expect(parseInstante('2026-12-12T10:20:00-03:00').isUtc, isTrue);
      expect(parseInstante('2026-12-12T10:20:00-03:00').hour, 13);
    });

    test('fração de 7 dígitos do .NET é aceita', () {
      final d = parseInstante('2026-12-12T10:20:00.1234567-03:00');
      expect(
        d.isAtSameMomentAs(DateTime.utc(2026, 12, 12, 13, 20, 0, 123, 456)),
        isTrue,
      );
    });
  });

  group('parseInstante sem offset', () {
    test(
      'texto sem deslocamento vira DateTime local (não UTC), campos intactos',
      () {
        final d = parseInstante('2026-12-12T10:20:00');
        expect(d.isUtc, isFalse);
        expect(d.hour, 10);
        expect(d.minute, 20);
      },
    );
  });

  group('parseHorarioDeParede', () {
    test('mantém a hora sem converter', () {
      final d = parseHorarioDeParede('2026-12-05T14:02:00');
      expect(d.hour, 14);
      expect(d.minute, 2);
      expect(d.day, 5);
      expect(formatarDataHora(d), '05/12/2026 14:02');
    });

    test('fração de 7 dígitos não muda a hora', () {
      final d = parseHorarioDeParede('2026-12-05T14:02:00.1234567');
      expect(d.hour, 14);
    });

    test('se vier offset por engano, ainda não converte', () {
      expect(parseHorarioDeParede('2026-12-05T14:02:00Z').hour, 14);
      expect(parseHorarioDeParede('2026-12-05T14:02:00-03:00').hour, 14);
      expect(parseHorarioDeParede('2026-12-05T14:02:00+0530').hour, 14);
    });

    test('separador com espaço e offset também não converte', () {
      expect(parseHorarioDeParede('2026-12-05 14:02:00Z').hour, 14);
      expect(parseHorarioDeParede('2026-12-05 14:02:00-03:00').hour, 14);
      expect(parseHorarioDeParede('2026-12-05 14:02:00').hour, 14);
      expect(parseHorarioDeParede('2026-12-05 14:02:00Z').isUtc, isFalse);
    });

    test('só data também funciona', () {
      final d = parseHorarioDeParede('2026-12-05');
      expect(d.day, 5);
      expect(d.hour, 0);
    });
  });
}
