import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/keyring_secret_store.dart';

void main() {
  test('Android keeps an entry it cannot read, in its own files', () {
    final options = KeyringSecretStore.storage.aOptions.toMap();

    expect(options['resetOnError'], 'false');
    expect(options['storageNamespace'], secretStorageNamespace);
  });

  test('no backup carries the keyring files', () {
    const xml = 'android/app/src/main/res/xml';
    final old = File('$xml/backup_rules.xml').readAsStringSync();
    final rules = File('$xml/data_extraction_rules.xml').readAsStringSync();
    final sections = [
      old,
      rules.split('<device-transfer>').first,
      rules.split('<device-transfer>').last,
    ];

    for (final file in [
      '$secretStorageNamespace.xml',
      'FlutterSecureKeyStorage:$secretStorageNamespace.xml',
      'FlutterSecureStorageConfiguration:$secretStorageNamespace.xml',
    ]) {
      for (final section in sections) {
        expect(
          section,
          contains('<exclude domain="sharedpref" path="$file"/>'),
        );
      }
    }
  });
}
