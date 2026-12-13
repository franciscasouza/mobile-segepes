import 'package:material_ui/material_ui.dart';

import 'logo_segepes.dart';

/// Peças visuais do protótipo SEGEPES (docs/prototipo), usadas pelas telas.
/// Só aparência: nenhuma delas decide nada a partir dos dados.

/// Cartão branco (ou `surface` no escuro) com cantos de 14 e sombra leve.
/// Com [aoTocar], o toque tem o efeito de tinta dentro dos cantos.
class Cartao extends StatelessWidget {
  const Cartao({
    super.key,
    required this.child,
    this.aoTocar,
    this.padding = const EdgeInsets.all(16),
    this.margem = const EdgeInsets.fromLTRB(16, 0, 16, 12),
  });

  final Widget child;
  final VoidCallback? aoTocar;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margem;

  static const raio = BorderRadius.all(Radius.circular(14));

  @override
  Widget build(BuildContext context) {
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: margem,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: raio,
          boxShadow: [
            BoxShadow(
              color: escuro ? const Color(0x40000000) : const Color(0x141B2E5E),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: raio,
          clipBehavior: Clip.antiAlias,
          child: aoTocar == null
              ? Padding(padding: padding, child: child)
              : InkWell(
                  onTap: aoTocar,
                  child: Padding(padding: padding, child: child),
                ),
        ),
      ),
    );
  }
}

/// Tons das etiquetas: as cores de estado do site.
enum Tom { sucesso, aviso, erro, info, neutro }

({Color fundo, Color texto}) coresDoTom(BuildContext context, Tom tom) {
  final escuro = Theme.of(context).brightness == Brightness.dark;
  return switch (tom) {
    Tom.sucesso => (
      fundo: const Color(0x1A28A745),
      texto: escuro ? const Color(0xFF48C767) : const Color(0xFF1E7E34),
    ),
    Tom.aviso => (
      fundo: const Color(0x2EF4C22B),
      texto: escuro ? const Color(0xFFFFD54F) : const Color(0xFF8A6A05),
    ),
    Tom.erro => (
      fundo: const Color(0x1AF44236),
      texto: escuro ? const Color(0xFFEF5350) : const Color(0xFFC62828),
    ),
    Tom.info => (
      fundo: const Color(0x240E8DED),
      texto: escuro ? const Color(0xFF82D4FA) : const Color(0xFF0A6CB5),
    ),
    Tom.neutro => (
      fundo: escuro ? const Color(0xFF2A333D) : const Color(0xFFEEF1F4),
      texto: escuro ? const Color(0xFFBEC8D0) : const Color(0xFF5A6A85),
    ),
  };
}

/// Etiqueta arredondada com o texto como veio.
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.texto, {super.key, this.tom = Tom.neutro});

  final String texto;
  final Tom tom;

  @override
  Widget build(BuildContext context) {
    final c = coresDoTom(context, tom);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.fundo,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(
          texto,
          style: TextStyle(
            color: c.texto,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Título de seção em caixa alta, cinza.
class TituloSecao extends StatelessWidget {
  const TituloSecao(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
    child: Text(
      texto.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.7,
        color: Theme.of(context).colorScheme.outline,
      ),
    ),
  );
}

/// Ícone dentro de um quadrado arredondado colorido.
class IconeQuadrado extends StatelessWidget {
  const IconeQuadrado(this.icone, {super.key, this.tom = Tom.info});

  final IconData icone;
  final Tom tom;

  @override
  Widget build(BuildContext context) {
    final c = coresDoTom(context, tom);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: c.fundo,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Icon(icone, size: 20, color: c.texto),
    );
  }
}

/// Cartão em degradê da marca, para o resumo no topo das telas.
class ResumoMarca extends StatelessWidget {
  const ResumoMarca({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: ClipRRect(
      borderRadius: Cartao.raio,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-0.35, -1),
            end: Alignment(0.35, 1),
            colors: [CoresMarca.inicio, CoresMarca.meio, CoresMarca.fim],
            stops: [0, 0.45, 1],
          ),
        ),
        child: Stack(
          children: [
            const Positioned(
              right: -50,
              top: -70,
              child: SizedBox.square(
                dimension: 180,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x1FFFFFFF),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Color(0xFFFFFFFF)),
                child: IconTheme.merge(
                  data: const IconThemeData(color: Color(0xFFFFFFFF)),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Barra de progresso fina, com um traço marcando [marca] (0 a 1), se houver.
class BarraProgresso extends StatelessWidget {
  const BarraProgresso({super.key, required this.valor, this.marca});

  final double valor;
  final double? marca;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final fundo = coresDoTom(context, Tom.neutro).fundo;
    return SizedBox(
      height: 12,
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: 6,
              decoration: BoxDecoration(
                color: fundo,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Container(
              height: 6,
              width: c.maxWidth * valor.clamp(0, 1),
              decoration: BoxDecoration(
                color: cores.primary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            if (marca != null)
              Positioned(
                left: (c.maxWidth * marca!.clamp(0, 1)) - 1,
                child: Container(
                  width: 2,
                  height: 12,
                  color: cores.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
