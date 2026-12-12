import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Os formatadores (core/format) dependem dos dados de pt_BR.
  await initializeDateFormatting('pt_BR');
  runApp(const ProviderScope(child: SegepesApp()));
}
