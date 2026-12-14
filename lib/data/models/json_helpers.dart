import '../../core/format/formatters.dart';

/// Número opcional: `null` continua `null` (nunca vira 0).
double? numeroOpcional(Object? v) => (v as num?)?.toDouble();

/// Inteiro opcional: `null` continua `null` (nunca vira 0).
int? inteiroOpcional(Object? v) => (v as num?)?.toInt();

/// Instante opcional: nulo ou malformado vira `null` em vez de derrubar o
/// modelo. Campos obrigatórios usam [parseInstante] direto (podem lançar
/// `FormatException`; o repositório trata).
DateTime? instanteOpcional(Object? v) {
  if (v is! String) return null;
  try {
    return parseInstante(v);
  } on FormatException {
    return null;
  }
}

/// Lista imutável a partir de JSON; ausente ou nula vira lista vazia.
List<T> listaDe<T>(Object? v, T Function(Map<String, dynamic>) leitor) =>
    List.unmodifiable(
      (v as List<dynamic>? ?? const <dynamic>[]).map(
        (e) => leitor(e as Map<String, dynamic>),
      ),
    );

/// Data civil `yyyy-MM-dd` (calendário da escola, sem fuso): lê só a parte da
/// data e devolve a meia-noite local, sem `toLocal`/`toUtc`. Malformada lança
/// `FormatException`.
DateTime dataCivil(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m == null) throw FormatException('Data inválida', s);
  final ano = int.parse(m[1]!);
  final mes = int.parse(m[2]!);
  final dia = int.parse(m[3]!);
  final d = DateTime(ano, mes, dia);
  if (d.year != ano || d.month != mes || d.day != dia) {
    throw FormatException('Data inválida', s);
  }
  return d;
}

/// [dataCivil] opcional: ausente vira `null`.
DateTime? dataCivilOpcional(Object? v) =>
    v == null ? null : dataCivil(v as String);

/// Lista de inteiros (ids); ausente ou nula vira lista vazia.
List<int> inteirosDe(Object? v) => List.unmodifiable(
  (v as List<dynamic>? ?? const <dynamic>[]).map((e) => (e as num).toInt()),
);
