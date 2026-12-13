import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'logo_segepes.dart';

/// Tela de abertura enquanto o app restaura a sessão (`/carregando`).
///
/// Continua a splash nativa sem emenda: o mesmo degradê e o selo do logo no
/// centro exato da tela. O nome e o lema entram logo abaixo, e um indicador
/// de progresso fica no rodapé.
class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    final semAnimacao = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Semantics(
        label: 'Carregando',
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: CoresMarca.degrade),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const _Circulos(),
              const Center(child: SeloSegepes()),
              LayoutBuilder(
                builder: (context, c) => Padding(
                  // Começa 18 abaixo do selo (96, centrado na tela).
                  padding: EdgeInsets.only(top: c.maxHeight / 2 + 48 + 18),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: semAnimacao
                          ? Duration.zero
                          : const Duration(milliseconds: 500),
                      curve: Curves.easeOut,
                      builder: (context, t, filho) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, 10 * (1 - t)),
                          child: filho,
                        ),
                      ),
                      child: const ExcludeSemantics(child: _Nome()),
                    ),
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 56,
                child: Center(
                  child: SizedBox.square(
                    dimension: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Color(0xFFFFFFFF),
                      backgroundColor: Color(0x59FFFFFF),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Nome extends StatelessWidget {
  const _Nome();

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'SEGEPES',
        style: TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
        ),
      ),
      SizedBox(height: 6),
      Text(
        'Toda a rotina acadêmica em um só lugar',
        style: TextStyle(color: Color(0xEBFFFFFF), fontSize: 14),
      ),
    ],
  );
}

/// Círculos translúcidos de fundo, como na tela de login do site.
class _Circulos extends StatelessWidget {
  const _Circulos();

  @override
  Widget build(BuildContext context) =>
      const ExcludeSemantics(child: CustomPaint(painter: _PintaCirculos()));
}

class _PintaCirculos extends CustomPainter {
  const _PintaCirculos();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void circulo(double x, double y, double r, double opacidade) =>
        canvas.drawCircle(
          Offset(w * x, h * y),
          w * r,
          Paint()..color = Color.fromRGBO(255, 255, 255, opacidade),
        );
    circulo(0.94, 0.06, 0.47, 0.10);
    circulo(0.03, 0.37, 0.25, 0.08);
    circulo(0.91, 0.89, 0.59, 0.10);
    circulo(0.09, 0.99, 0.19, 0.07);
  }

  @override
  bool shouldRepaint(_PintaCirculos old) => false;
}
