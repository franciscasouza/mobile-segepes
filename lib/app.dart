import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/ui/tema.dart';
import 'core/ui/tema_provider.dart';
import 'features/auth/auth_controller.dart';
import 'features/shell/router.dart';
import 'push/push_coordinator.dart';

/// Raiz do app: tema Material 3, pt-BR e roteador. Dispara `restaurar()` uma
/// vez depois do primeiro frame (nunca bloqueia o `runApp`) e liga o push à
/// sessão durante toda a vida do app.
class SegepesApp extends ConsumerStatefulWidget {
  const SegepesApp({super.key});

  @override
  ConsumerState<SegepesApp> createState() => _SegepesAppState();
}

class _SegepesAppState extends ConsumerState<SegepesApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Antes de restaurar: o coordenador já escuta as mudanças de sessão
      // (e o serviço de push, se for o caso, já está pronto).
      ref.read(pushCoordinatorProvider);
      _restaurar();
    });
  }

  /// `restaurar` não deve lançar, mas, se lançar, o app não pode ficar preso
  /// no spinner: cai para NaoAutenticado (e nada vai ao log).
  Future<void> _restaurar() async {
    final auth = ref.read(authControllerProvider.notifier);
    try {
      await auth.restaurar();
    } catch (_) {
      if (mounted) auth.falhaNaRestauracao();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SEGEPES',
      theme: temaClaro(),
      darkTheme: temaEscuro(),
      themeMode: ref.watch(temaProvider),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      // Ícones da barra de status conforme o tema. Telas sobre fundo de cor
      // (a splash) declaram o próprio estilo, que vence este.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: child!,
      ),
    );
  }
}
