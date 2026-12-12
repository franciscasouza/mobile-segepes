import 'dart:async';

import 'package:segepes_app/push/push_service.dart';

/// `PushService` falso: sem Firebase; os eventos são disparados pelo teste e
/// as chamadas ficam registradas.
class FakePushService implements PushService {
  final _token = StreamController<String>.broadcast();
  final _toque = StreamController<PushRecebido>.broadcast();
  final _primeiroPlano = StreamController<PushRecebido>.broadcast();

  int iniciarChamadas = 0;
  int obterTokenChamadas = 0;
  int apagarTokenChamadas = 0;

  /// Token devolvido por `obterToken` (`null` = ainda sem token).
  String? tokenAtual = 'token-1';

  /// Se definido, `iniciar`/`obterToken`/`apagarToken` lançam isto.
  Object? erro;

  void renovarToken(String novo) => _token.add(novo);
  void tocar(PushRecebido p) => _toque.add(p);
  void receberEmPrimeiroPlano(PushRecebido p) => _primeiroPlano.add(p);

  @override
  Future<void> iniciar() async {
    iniciarChamadas++;
    if (erro != null) throw erro!;
  }

  @override
  Stream<String> get tokenRenovado => _token.stream;

  @override
  Stream<PushRecebido> get aoTocar => _toque.stream;

  @override
  Stream<PushRecebido> get emPrimeiroPlano => _primeiroPlano.stream;

  @override
  Future<String?> obterToken() async {
    obterTokenChamadas++;
    if (erro != null) throw erro!;
    return tokenAtual;
  }

  @override
  Future<void> apagarToken() async {
    apagarTokenChamadas++;
    if (erro != null) throw erro!;
  }
}
