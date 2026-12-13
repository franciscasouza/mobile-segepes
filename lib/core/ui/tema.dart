import 'package:material_ui/material_ui.dart';

/// Identidade visual do SEGEPES, tirada do site (variáveis `--sg-*`):
/// azul `#0E8DED`, cinza-azulado `#39465F`, fonte Public Sans, cantos de 8 em
/// botões e campos. O tema escuro usa as cores escuras da tela de login do
/// site (`#131920`, `#1D2630`).
abstract final class CoresSegepes {
  static const primaria = Color(0xFF0E8DED);
  static const primariaEscura = Color(0xFF0A6CB5);
  static const primariaClara = Color(0xFF3EA5F5);
  static const secundaria = Color(0xFF39465F);
  static const perigo = Color(0xFFF44236);
  static const titulo = Color(0xFF1D2630);
  static const fundoClaro = Color(0xFFF4F7FA);
  static const bordaClara = Color(0xFFDBE0E5);
  static const fundoEscuro = Color(0xFF131920);
  static const superficieEscura = Color(0xFF1D2630);
  static const bordaEscura = Color(0xFF3E4853);
}

const _fonte = 'Public Sans';

ThemeData temaClaro() {
  final cores = ColorScheme.fromSeed(
    seedColor: CoresSegepes.primaria,
    primary: CoresSegepes.primaria,
    onPrimary: const Color(0xFFFFFFFF),
    secondary: CoresSegepes.secundaria,
    onSecondary: const Color(0xFFFFFFFF),
    error: CoresSegepes.perigo,
    surface: const Color(0xFFFFFFFF),
    onSurface: CoresSegepes.titulo,
    onSurfaceVariant: CoresSegepes.secundaria,
    surfaceContainerLowest: const Color(0xFFFFFFFF),
    surfaceContainerLow: const Color(0xFFFFFFFF),
    surfaceContainer: CoresSegepes.fundoClaro,
    outline: const Color(0xFF8996A4),
    outlineVariant: CoresSegepes.bordaClara,
  );
  return _tema(cores, fundo: CoresSegepes.fundoClaro);
}

ThemeData temaEscuro() {
  final cores = ColorScheme.fromSeed(
    seedColor: CoresSegepes.primaria,
    brightness: Brightness.dark,
    primary: CoresSegepes.primariaClara,
    onPrimary: const Color(0xFFFFFFFF),
    secondary: const Color(0xFFBEC8D0),
    error: const Color(0xFFEF5350),
    surface: CoresSegepes.superficieEscura,
    onSurface: const Color(0xFFE2E8F0),
    onSurfaceVariant: const Color(0xFFBFBFBF),
    surfaceContainerLowest: CoresSegepes.fundoEscuro,
    surfaceContainerLow: CoresSegepes.superficieEscura,
    surfaceContainer: CoresSegepes.superficieEscura,
    outline: const Color(0xFF8996A4),
    outlineVariant: CoresSegepes.bordaEscura,
  );
  return _tema(cores, fundo: CoresSegepes.fundoEscuro);
}

ThemeData _tema(ColorScheme cores, {required Color fundo}) {
  const raio = BorderRadius.all(Radius.circular(8));
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: cores,
    fontFamily: _fonte,
    scaffoldBackgroundColor: fundo,
  );
  final texto = base.textTheme;
  return base.copyWith(
    textTheme: texto.copyWith(
      headlineMedium: texto.headlineMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
      titleLarge: texto.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: texto.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: texto.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: fundo,
      surfaceTintColor: const Color(0x00000000),
      scrolledUnderElevation: 0,
      // Tamanho explícito: o estilo do tema de texto só ganha tamanho quando
      // o Theme é lido, e o do AppBar não passa por isso.
      titleTextStyle: TextStyle(
        fontFamily: _fonte,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: cores.onSurface,
      ),
      iconTheme: IconThemeData(color: cores.onSurfaceVariant),
      actionsIconTheme: IconThemeData(color: cores.onSurfaceVariant),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: cores.surface,
      surfaceTintColor: const Color(0x00000000),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: cores.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: const RoundedRectangleBorder(borderRadius: raio),
        textStyle: const TextStyle(
          fontFamily: _fonte,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: const RoundedRectangleBorder(borderRadius: raio),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cores.surface,
      border: OutlineInputBorder(
        borderRadius: raio,
        borderSide: BorderSide(color: cores.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: raio,
        borderSide: BorderSide(color: cores.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: raio,
        borderSide: BorderSide(color: cores.primary, width: 2),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cores.surface,
      surfaceTintColor: const Color(0x00000000),
      indicatorColor: cores.primary.withValues(alpha: 0.14),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: cores.primary,
      foregroundColor: cores.onPrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      extendedTextStyle: const TextStyle(
        fontFamily: _fonte,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ),
    dividerTheme: DividerThemeData(color: cores.outlineVariant),
  );
}
