import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Armazenamento chave-valor seguro (Keychain/Keystore). Abstração fina para
/// permitir fakes em memória nos testes.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Implementação sobre `flutter_secure_storage`. Verificada em aparelho
/// (checklist da Task 18); não é testada em `flutter test`.
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // v11 removeu `encryptedSharedPreferences`: o padrão já é AES-GCM com
            // chave protegida pelo Android Keystore.
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
