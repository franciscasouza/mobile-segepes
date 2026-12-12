import 'package:segepes_app/data/storage/secure_store.dart';

/// Armazenamento em memória para testes. [latency] força intercalação de
/// chamadas assíncronas (útil para testar concorrência).
class InMemorySecureStore implements SecureKeyValueStore {
  InMemorySecureStore({this.latency = Duration.zero});

  final Duration latency;
  final Map<String, String> values = <String, String>{};
  int writeCount = 0;

  Future<void> _wait() => Future<void>.delayed(latency);

  @override
  Future<String?> read(String key) async {
    await _wait();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    await _wait();
    writeCount++;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    await _wait();
    values.remove(key);
  }
}
