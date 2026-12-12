import 'package:flutter/services.dart';

/// Máscara `000.000.000-00` para campo de CPF: aceita só dígitos (inclusive
/// colados já formatados), limita a 11 e deixa o cursor no fim.
class CpfInputFormatter extends TextInputFormatter {
  const CpfInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digitos = soDigitos(newValue.text);
    final limitado = digitos.length > 11 ? digitos.substring(0, 11) : digitos;
    final texto = _mascarar(limitado);
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }

  /// Só os dígitos de [texto].
  static String soDigitos(String texto) => texto.replaceAll(RegExp(r'\D'), '');

  static String _mascarar(String d) {
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 3 || i == 6) b.write('.');
      if (i == 9) b.write('-');
      b.write(d[i]);
    }
    return b.toString();
  }
}
