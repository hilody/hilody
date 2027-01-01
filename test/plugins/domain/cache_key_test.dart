import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/run/cache_key.dart';

void main() {
  const session = (host: 'music.example.com', revocations: 0);

  String key({
    bool persistStorage = true,
    String installId = 'p',
    int updatedAt = 1,
    int storageRev = 0,
    Map<String, Object?> config = const {'apiKey': 'a', 'server': 's'},
    RunSession? session,
  }) => pluginCacheKey(
    persistStorage: persistStorage,
    installId: installId,
    updatedAt: updatedAt,
    storageRev: storageRev,
    storedConfig: config,
    session: session,
  );

  test('the same plugin in the same state shares a space', () {
    expect(key(), key(config: const {'server': 's', 'apiKey': 'a'}));
    expect(key(session: session), key(session: session));
  });

  test('another install, update, wipe or setting is another space', () {
    expect(key(installId: 'q'), isNot(key()));
    expect(key(updatedAt: 2), isNot(key()));
    expect(key(storageRev: 1), isNot(key()));
    expect(key(config: const {'apiKey': 'b', 'server': 's'}), isNot(key()));
  });

  test('a signed-in run has a space of its own', () {
    expect(key(session: session), isNot(key()));
    expect(
      key(session: (host: 'other.example.com', revocations: 0)),
      isNot(key(session: session)),
    );
    // Taken back and allowed again: the next sign-in may be another account.
    expect(
      key(session: (host: session.host, revocations: 1)),
      isNot(key(session: session)),
    );
  });

  test('a setting is not readable from the name', () {
    expect(key(config: const {'apiKey': 'sk-secret'}), isNot(contains('sk-')));
  });

  test('a run that keeps no storage gets a space of its own', () {
    expect(key(persistStorage: false, session: session), '');
  });
}
