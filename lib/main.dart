import 'dart:developer' as developer;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'app_providers.dart';
import 'core/ui/limpar_imagens.dart';
import 'data/storage/marca_de_instalacao.dart';
import 'push/fcm_push_service.dart';
import 'push/push_service.dart';

/// Push só existe com o Firebase configurado (`google-services.json` /
/// `GoogleService-Info.plist`, nunca versionados). Sem isso, ou se a
/// inicialização falhar, o app segue com [NoopPushService].
Future<PushService> _iniciarPush() async {
  try {
    await Firebase.initializeApp();
    if (Firebase.apps.isNotEmpty) return FcmPushService();
  } catch (_) {
    // Falta de configuração é o caso esperado em desenvolvimento.
  }
  developer.log('push desativado', name: 'push');
  return NoopPushService();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Os formatadores (core/format) dependem dos dados de pt_BR.
  await initializeDateFormatting('pt_BR');
  final push = await _iniciarPush();
  runApp(
    ProviderScope(
      overrides: [
        pushServiceProvider.overrideWithValue(push),
        // Instalação nova (marca ausente) apaga a sessão que sobrou no
        // Keychain do iOS.
        marcaDeInstalacaoProvider.overrideWithValue(ArquivoMarcaDeInstalacao()),
        // Logout/expiração tiram a foto decodificada da memória.
        aoEncerrarSessaoProvider.overrideWithValue(limparImagensDecodificadas),
      ],
      child: const SegepesApp(),
    ),
  );
}
