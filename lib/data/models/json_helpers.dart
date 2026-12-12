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
