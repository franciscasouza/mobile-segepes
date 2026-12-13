import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segepes_app/core/ui/limpar_imagens.dart';

class _Pendente extends ImageStreamCompleter {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('limparImagensDecodificadas esvazia o imageCache do Flutter', () async {
    final cache = PaintingBinding.instance.imageCache;
    const chave = 'foto-de-teste';
    cache.putIfAbsent(chave, _Pendente.new);
    expect(cache.statusForKey(chave).tracked, isTrue);

    await limparImagensDecodificadas();

    expect(cache.statusForKey(chave).untracked, isTrue);
    expect(cache.currentSize, 0);
    expect(cache.liveImageCount, 0);
    expect(cache.pendingImageCount, 0);
  });
}
