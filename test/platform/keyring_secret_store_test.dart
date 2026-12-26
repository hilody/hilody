import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/keyring_secret_store.dart';

void main() {
  test('Android keeps an entry it cannot read, in its own files', () {
    final options = KeyringSecretStore.storage.aOptions.toMap();

    expect(options['resetOnError'], 'false');
    expect(options['storageNamespace'], secretStorageNamespace);
  });
}
