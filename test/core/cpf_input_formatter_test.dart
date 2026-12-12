import 'package:flutter_test/flutter_test.dart';
import 'package:segepes_app/core/format/cpf_input_formatter.dart';

String _aplicar(String texto) => const CpfInputFormatter()
    .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: texto))
    .text;

void main() {
  test('mascara progressivamente', () {
    expect(_aplicar(''), '');
    expect(_aplicar('529'), '529');
    expect(_aplicar('5299'), '529.9');
    expect(_aplicar('529982'), '529.982');
    expect(_aplicar('5299822'), '529.982.2');
    expect(_aplicar('529982247'), '529.982.247');
    expect(_aplicar('5299822472'), '529.982.247-2');
    expect(_aplicar('52998224725'), '529.982.247-25');
  });

  test('ignora não dígitos, limita a 11 e aceita texto já formatado', () {
    expect(_aplicar('abc529.982.247-25999'), '529.982.247-25');
    expect(_aplicar('529.982.247-25'), '529.982.247-25');
  });

  test('cursor fica no fim', () {
    final v = const CpfInputFormatter().formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: '5299'),
    );
    expect(v.selection.baseOffset, v.text.length);
  });

  test('soDigitos', () {
    expect(CpfInputFormatter.soDigitos('529.982.247-25'), '52998224725');
  });
}
