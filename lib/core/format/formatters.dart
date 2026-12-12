import 'package:intl/intl.dart';

const _semValor = '—';
const _locale = 'pt_BR';

const _dias = [
  'Domingo',
  'Segunda-feira',
  'Terça-feira',
  'Quarta-feira',
  'Quinta-feira',
  'Sexta-feira',
  'Sábado',
];

/// Número no formato pt-BR (vírgula decimal). Só `null` (ou valor não
/// finito) vira "—"; zero real é zero.
String formatarNumero(num? v, {int casas = 1}) {
  if (v == null || v.isNaN || v.isInfinite) return _semValor;
  final f = NumberFormat.decimalPatternDigits(
    locale: _locale,
    decimalDigits: casas,
  );
  final s = f.format(v);
  // "-0,0" (negativo que arredonda a zero) não tem sentido para o usuário.
  return s.startsWith('-') && !s.contains(RegExp('[1-9]')) ? s.substring(1) : s;
}

/// Percentual como o servidor mandou (o app não calcula), ex.: `87,5%`.
String formatarPercentual(num? v) {
  if (v == null || v.isNaN || v.isInfinite) return _semValor;
  return '${formatarNumero(v)}%';
}

/// Instante no fuso do aparelho: `dd/MM/yyyy HH:mm`. Exige
/// `initializeDateFormatting('pt_BR')` antes (no `main` e nos testes).
String formatarDataHora(DateTime d) =>
    DateFormat('dd/MM/yyyy HH:mm', _locale).format(d.toLocal());

/// Data no fuso do aparelho: `dd/MM/yyyy`. Datas puras (`yyyy-MM-dd`) já
/// nascem locais, então não deslocam o dia.
String formatarData(DateTime d) =>
    DateFormat('dd/MM/yyyy', _locale).format(d.toLocal());

/// `0` = Domingo ... `6` = Sábado. Fora disso devolve "—".
String diaDaSemana(int n) => n >= 0 && n < _dias.length ? _dias[n] : _semValor;

/// Lê texto ISO-8601 com deslocamento (`-03:00`, `+00:00`, `Z`) e devolve o
/// instante em UTC. Use `.toLocal()` (ou [formatarDataHora]) ao exibir.
/// Texto **sem** deslocamento não é UTC: `DateTime.parse` o devolve como
/// horário local do aparelho (campos como vieram). Para o campo sem fuso de
/// `notificacoes.data`, use [parseHorarioDeParede].
DateTime parseInstante(String s) => DateTime.parse(s);

/// Lê horário do servidor **sem fuso** (`notificacoes.data`) como horário de
/// parede: os campos de hora ficam como vieram, sem conversão. Se por engano
/// vier com deslocamento, ele é descartado em vez de convertido.
DateTime parseHorarioDeParede(String s) {
  // Separador de data e hora: `T` (ISO) ou espaço.
  final t = s.indexOf(RegExp('[T ]'));
  if (t < 0) return DateTime.parse(s);
  final sufixo = RegExp(r'(Z|[+-]\d{2}(:?\d{2})?)$');
  final hora = s.substring(t + 1).replaceFirst(sufixo, '');
  return DateTime.parse('${s.substring(0, t)}T$hora');
}
