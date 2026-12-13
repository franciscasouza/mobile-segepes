import 'package:material_ui/material_ui.dart';

/// Tira da memória as imagens decodificadas pelo Flutter (a foto da
/// carteirinha fica no `imageCache` global depois que a tela fecha). Usado
/// como gancho de fim de sessão (logout e expiração) no `main.dart`.
Future<void> limparImagensDecodificadas() async {
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
}
