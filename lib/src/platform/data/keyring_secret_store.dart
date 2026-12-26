import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/secret_store.dart';

/// Android keeps the entries in the shared preferences files named after this,
/// which the backup rules leave out.
const secretStorageNamespace = 'hilody_sessions';

/// [SecretStore] on `flutter_secure_storage`: libsecret on Linux, the Android
/// keystore on Android.
class KeyringSecretStore implements SecretStore {
  const KeyringSecretStore();

  static const storage = FlutterSecureStorage(
    // The default of the package deletes what it cannot decrypt and answers
    // null. An own namespace keeps these keys apart from other secrets.
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: secretStorageNamespace,
    ),
  );

  @override
  Future<String?> read(String name) => storage.read(key: name);

  @override
  Future<void> write(String name, String value) =>
      storage.write(key: name, value: value);

  @override
  Future<void> delete(String name) => storage.delete(key: name);
}
