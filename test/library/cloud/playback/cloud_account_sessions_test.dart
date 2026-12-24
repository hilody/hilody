import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/storage/data/webdav/webdav_source.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../../../database/support/test_db.dart';

const _auth = '{"auth":{"password":"p"}}';

Future<void> _account(
  AppDatabase db,
  String uid, {
  String kind = 'webdav',
  String config = _auth,
}) async {
  final id = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: uid,
          kind: kind,
          name: uid,
          account: const Value('u'),
          root: const Value('https://host.test'),
          configJson: Value(config),
          addedAt: 0,
          updatedAt: 0,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(
        SourceMountsCompanion.insert(
          sourceId: Value(id),
          enabled: const Value(true),
          addedAt: 0,
        ),
      );
}

/// A source whose provider does not scan although its traits say so.
final class _Broken implements CloudSource {
  @override
  String get kind => 'webdav';
  @override
  CloudSourceTraits get traits => const WebDavSource().traits;
  @override
  StorageProvider open(CloudOpenRequest request) => _Nothing();

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Nothing implements StorageProvider {
  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late AppDatabase db;
  late SourceHttpClient http;
  late Set<String> needsLogin;
  late List<String> refused;
  setUp(() {
    db = openTestDb();
    http = SourceHttpClient();
    needsLogin = {};
    refused = [];
  });
  tearDown(() async {
    http.close();
    await db.close();
  });

  CloudAccountSessions open({
    CloudSource? Function(String kind)? sourceOf,
    CloudSourceCheck? blockOf,
  }) {
    final sessions = CloudAccountSessions(
      db,
      CloudConnections(
        http: http,
        sourceOf: sourceOf ?? (_) => const WebDavSource(),
        blockOf: blockOf ?? (_) => null,
      ),
      isNeedsLogin: needsLogin.contains,
      onAuthFailed: refused.add,
    );
    addTearDown(sessions.close);
    return sessions;
  }

  Matcher fails(CloudProviderFailure reason) =>
      isA<Err<StorageProvider, CloudProviderFailure>>().having(
        (r) => r.error,
        'error',
        reason,
      );

  test('not ready before the list is read and after close', () async {
    await _account(db, 'a');
    final sessions = open();
    expect(sessions.providerFor('a'), fails(CloudProviderFailure.notReady));
    await sessions.ready;
    await sessions.close();
    expect(sessions.providerFor('a'), fails(CloudProviderFailure.notReady));
  });

  test('removed and needs login', () async {
    await _account(db, 'a');
    await _account(db, 'empty', config: '{}');
    final sessions = open();
    await sessions.ready;
    expect(sessions.providerFor('gone'), fails(CloudProviderFailure.removed));
    needsLogin.add('a');
    expect(sessions.providerFor('a'), fails(CloudProviderFailure.needsLogin));
    expect(
      sessions.providerFor('empty'),
      fails(CloudProviderFailure.needsLogin),
    );
    expect(refused, isEmpty);
  });

  test('a kind no source registered', () async {
    await _account(db, 'a');
    final sessions = open(sourceOf: (_) => null);
    await sessions.ready;
    expect(
      sessions.providerFor('a'),
      fails(CloudProviderFailure.notRegistered),
    );
  });

  test('an account of an unknown source stays live', () async {
    await _account(db, 'a', kind: 'other');
    final sessions = open(sourceOf: (_) => null);
    await sessions.ready;
    expect(sessions.live('a'), isNotNull);
    expect(
      sessions.providerFor('a'),
      fails(CloudProviderFailure.notRegistered),
    );
    expect(refused, isEmpty);
  });

  test('a source that breaks its own contract', () async {
    await _account(db, 'a');
    final sessions = open(sourceOf: (_) => _Broken());
    await sessions.ready;
    expect(
      sessions.providerFor('a'),
      fails(CloudProviderFailure.misconfigured),
    );
  });

  test('any other failure while building', () async {
    await _account(db, 'a');
    final sessions = open(sourceOf: (_) => throw StateError('boom'));
    await sessions.ready;
    expect(sessions.providerFor('a'), fails(CloudProviderFailure.failed));
  });

  test('a cached provider still answers after its kind is locked', () async {
    await _account(db, 'a');
    var locked = false;
    final sessions = open(
      blockOf: (_) => locked ? CloudSourceBlock.locked : null,
    );
    await sessions.ready;
    final ok = isA<Ok<StorageProvider, CloudProviderFailure>>();
    expect(sessions.providerFor('a'), ok);
    locked = true;
    expect(sessions.providerFor('a'), ok);
  });
}
