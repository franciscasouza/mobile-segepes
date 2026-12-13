import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/errors/app_exception.dart';
import 'package:segepes_app/core/format/formatters.dart';
import 'package:segepes_app/core/ui/error_view.dart';
import 'package:segepes_app/core/ui/loading_view.dart';
import 'package:segepes_app/core/ui/offline_badge.dart';
import 'package:segepes_app/core/ui/splash_view.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

AppException _erro(AppErrorCode code, [String message = 'msg do servidor']) =>
    AppException(code: code, message: message);

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('ErrorView', () {
    testWidgets('requisicaoInvalida mostra a mensagem do servidor', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(ErrorView(_erro(AppErrorCode.requisicaoInvalida, 'CPF inválido'))),
      );
      expect(find.text('CPF inválido'), findsOneWidget);
    });

    testWidgets('perfilNaoDisponivel mostra a mensagem do servidor', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          ErrorView(
            _erro(AppErrorCode.perfilNaoDisponivel, 'Perfil indisponível.'),
          ),
        ),
      );
      expect(find.text('Perfil indisponível.'), findsOneWidget);
    });

    testWidgets('manutencao usa a message do servidor', (tester) async {
      await tester.pumpWidget(
        _app(ErrorView(_erro(AppErrorCode.manutencao, 'Volta às 22h.'))),
      );
      expect(find.text('Volta às 22h.'), findsOneWidget);
    });

    testWidgets('manutencao com message vazia usa o texto padrão', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(ErrorView(_erro(AppErrorCode.manutencao, '  '))),
      );
      expect(
        find.text('Sistema em manutenção. Tente novamente mais tarde.'),
        findsOneWidget,
      );
    });

    testWidgets('muitasRequisicoes sugere aguardar', (tester) async {
      await tester.pumpWidget(
        _app(ErrorView(_erro(AppErrorCode.muitasRequisicoes, 'texto puro'))),
      );
      expect(find.textContaining('Aguarde'), findsOneWidget);
      expect(find.text('texto puro'), findsNothing);
    });

    testWidgets('texto genérico para offline e erroInterno', (tester) async {
      await tester.pumpWidget(_app(ErrorView(_erro(AppErrorCode.offline))));
      expect(find.textContaining('conexão'), findsOneWidget);
      expect(find.text('msg do servidor'), findsNothing);

      await tester.pumpWidget(_app(ErrorView(_erro(AppErrorCode.erroInterno))));
      expect(find.text('msg do servidor'), findsNothing);
      expect(find.textContaining('Tente novamente'), findsOneWidget);
    });

    testWidgets('naoEncontrado diz que não existe mais, sem retry', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          ErrorView(_erro(AppErrorCode.naoEncontrado), aoTentarDeNovo: () {}),
        ),
      );
      expect(find.textContaining('não existe mais'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('"Tentar novamente" só aparece com callback', (tester) async {
      await tester.pumpWidget(_app(ErrorView(_erro(AppErrorCode.offline))));
      expect(find.text('Tentar novamente'), findsNothing);

      var chamadas = 0;
      await tester.pumpWidget(
        _app(
          ErrorView(
            _erro(AppErrorCode.offline),
            aoTentarDeNovo: () => chamadas++,
          ),
        ),
      );
      expect(find.text('Tentar novamente'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      expect(chamadas, 1);
    });

    testWidgets('muitasRequisicoes oferece retry só com callback', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(ErrorView(_erro(AppErrorCode.muitasRequisicoes))),
      );
      expect(find.text('Tentar novamente'), findsNothing);
      await tester.pumpWidget(
        _app(
          ErrorView(
            _erro(AppErrorCode.muitasRequisicoes),
            aoTentarDeNovo: () {},
          ),
        ),
      );
      expect(find.text('Tentar novamente'), findsOneWidget);
    });

    testWidgets('retry só em erros transitórios', (tester) async {
      const transitorios = {
        AppErrorCode.offline,
        AppErrorCode.erroInterno,
        AppErrorCode.manutencao,
        AppErrorCode.muitasRequisicoes,
        AppErrorCode.desconhecido,
      };
      for (final code in AppErrorCode.values) {
        await tester.pumpWidget(
          _app(ErrorView(_erro(code), aoTentarDeNovo: () {})),
        );
        expect(
          find.text('Tentar novamente'),
          transitorios.contains(code) ? findsOneWidget : findsNothing,
          reason: code.name,
        );
      }
    });

    testWidgets('cancelado, sessaoInvalida e senhaTrocaObrigatoria não '
        'mostram nada', (tester) async {
      for (final code in [
        AppErrorCode.cancelado,
        AppErrorCode.sessaoInvalida,
        AppErrorCode.senhaTrocaObrigatoria,
      ]) {
        await tester.pumpWidget(
          _app(ErrorView(_erro(code), aoTentarDeNovo: () {})),
        );
        expect(find.byType(Text), findsNothing, reason: code.name);
        expect(find.text('Tentar novamente'), findsNothing);
      }
    });

    test('erroSilencioso: só cancelado, sessaoInvalida e '
        'senhaTrocaObrigatoria', () {
      for (final code in AppErrorCode.values) {
        expect(
          _erro(code).erroSilencioso,
          code == AppErrorCode.cancelado ||
              code == AppErrorCode.sessaoInvalida ||
              code == AppErrorCode.senhaTrocaObrigatoria,
          reason: code.name,
        );
      }
    });

    test('toda categoria visível tem mensagem não vazia', () {
      for (final code in AppErrorCode.values) {
        expect(
          mensagemDeErro(_erro(code, '')).trim(),
          isNotEmpty,
          reason: code.name,
        );
      }
    });
  });

  testWidgets('LoadingView mostra um indicador de progresso', (tester) async {
    await tester.pumpWidget(_app(const LoadingView()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('SplashView mostra o nome, o lema e o progresso', (tester) async {
    await tester.pumpWidget(_app(const SplashView()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('SEGEPES'), findsOneWidget);
    expect(find.text('Toda a rotina acadêmica em um só lugar'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Carregando'), findsOneWidget);
  });

  group('OfflineBadge', () {
    testWidgets('mostra a data em horário local', (tester) async {
      final instante = DateTime.utc(2026, 3, 5, 23, 30);
      await tester.pumpWidget(_app(OfflineBadge(instante)));
      expect(
        find.text('Atualizado em ${formatarDataHora(instante)} — sem conexão'),
        findsOneWidget,
      );
      final local = instante.toLocal();
      final dia = local.day.toString().padLeft(2, '0');
      final hora = local.hour.toString().padLeft(2, '0');
      expect(find.textContaining('$dia/'), findsOneWidget);
      expect(find.textContaining('$hora:'), findsOneWidget);
    });
  });
}
