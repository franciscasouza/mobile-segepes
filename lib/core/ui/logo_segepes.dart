import 'package:material_ui/material_ui.dart';

/// Cores da marca SEGEPES, as mesmas do site (degradê da tela de login).
abstract final class CoresMarca {
  static const inicio = Color(0xFF81C8FA);
  static const meio = Color(0xFF3EA5F5);
  static const fim = Color(0xFF5AB5F7);

  /// O degradê da marca. Vertical, igual ao da splash nativa (Android e
  /// iOS), para a troca da splash nativa para o Flutter não aparecer.
  static const degrade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [inicio, meio, fim],
    stops: [0, 0.45, 1],
  );
}

/// Selo do logo: quadrado arredondado translúcido com o capelo branco, o
/// mesmo desenho do site. Feito para ficar sobre o degradê da marca.
class SeloSegepes extends StatelessWidget {
  const SeloSegepes({super.key, this.tamanho = 96});

  final double tamanho;

  @override
  Widget build(BuildContext context) => Container(
    width: tamanho,
    height: tamanho,
    decoration: BoxDecoration(
      color: const Color(0x38FFFFFF), // branco 22%
      borderRadius: BorderRadius.circular(tamanho * 26 / 96),
    ),
    alignment: Alignment.center,
    child: CustomPaint(
      size: Size.square(tamanho * 56 / 96),
      painter: const _Capelo(Color(0xFFFFFFFF)),
    ),
  );
}

/// O capelo do logo, desenhado numa grade de 24 × 24 com traço de 1,8.
class _Capelo extends CustomPainter {
  const _Capelo(this.cor);

  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final traco = Paint()
      ..color = cor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final caminho = Path()
      ..moveTo(12, 3)
      ..lineTo(2, 8)
      ..lineTo(12, 13)
      ..lineTo(22, 8)
      ..close()
      ..moveTo(6, 10.5)
      ..lineTo(6, 16)
      ..cubicTo(6, 17.5, 8.5, 19, 12, 19)
      ..cubicTo(15.5, 19, 18, 17.5, 18, 16)
      ..lineTo(18, 10.5)
      ..moveTo(22, 8)
      ..lineTo(22, 14);
    canvas.drawPath(caminho, traco);
  }

  @override
  bool shouldRepaint(_Capelo old) => old.cor != cor;
}
