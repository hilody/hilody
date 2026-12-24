import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/data/proxy/install_watcher.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../tracks/tracks_test_support.dart';

class _Rows extends PluginRows {
  _Rows(super.db);

  final feed = StreamController<List<PluginRow>>();

  @override
  Stream<List<PluginRow>> watchLive() => feed.stream;
}

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late List<String> drops;
  late InstallWatcher watcher;
  var tick = 1000;

  Future<void> settle() =>
      // reuse-ok: test-real-sleep: negative-wait: lets the live-rows stream reach the watcher; its callers check that nothing was dropped
      Future<void>.delayed(const Duration(milliseconds: 50));

  setUp(() async {
    db = openTestDb();
    rows = PluginRows(db, clock: () => ++tick);
    drops = [];
  });
  tearDown(() async {
    await watcher.close();
    await db.close();
  });

  Map<String, Object?> manifest(List<String> hosts) =>
      streamingWith(name: 'Audius', hosts: hosts);

  test('the first emission is ready and drops nothing', () async {
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    expect(watcher.isReady, isTrue);
    expect(watcher.view(row.installId)?.name, 'Audius');
    expect(drops, isEmpty);
  });

  test('the view maps the install row', () async {
    final repo = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    final file = await installStreaming(
      rows,
      installId: testInstallId(2),
      source: const PluginSource.file('x.zip'),
      manifest: manifest(['b.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    final r = watcher.view(repo.installId)!;
    expect(r.installedAt, repo.installedAt);
    expect(r.account, pluginSourceAccount(repo));
    expect(r.account, isNull);
    expect(r.manifestHosts, {'a.example.com'});
    expect(r.consentedHosts, {'a.example.com'});
    final f = watcher.view(file.installId)!;
    expect(f.account, 'install:${file.installedAt}');
    expect(f.site.installId, file.installId);
    expect(f.site.sourceName, 'Audius');
    expect(f.site.manifestHosts, {'b.example.com'});
  });

  test('a metadata plugin has no view unless it is asked for', () async {
    final json = metadataManifest();
    final package = packageOf(json, {
      for (final f in (json['script']! as Map).values)
        'src/$f': 'function execute(i) { return i; }',
    });
    final (_, row) = await rows.installOrRevive(
      testInstallId(3),
      draftOf(package),
      repoSource,
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    expect(watcher.view(row.installId), isNull);
    final covers = InstallWatcher(
      rows,
      onDrop: drops.add,
      kinds: const {PluginKind.metadata},
    );
    await covers.ready;
    expect(covers.view(row.installId), isNotNull);
    await covers.close();
  });

  test('a removal drops once and keeps the name', () async {
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    await rows.remove(row.installId);
    expect(drops, isEmpty);
    await until(() => drops.length == 1, what: 'the removal drop');
    expect(drops, [row.installId]);
    expect(watcher.view(row.installId), isNull);
    expect(watcher.nameOf(row.installId), 'Audius');
  });

  test('a removal and a reinstall in one emission drop once', () async {
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    await rows.transaction(() async {
      await rows.remove(row.installId);
      await installStreaming(
        rows,
        installId: row.installId,
        manifest: manifest(['a.example.com']),
      );
    });
    expect(drops, isEmpty);
    await until(() => drops.length == 1, what: 'the reinstall drop');
    expect(drops, [row.installId]);
    expect(watcher.view(row.installId)!.installedAt, isNot(row.installedAt));
  });

  test('an update refreshes the hosts and drops nothing', () async {
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    final json = manifest(['a.example.com', 'new.example.com']);
    final package = packageOf(json, {
      for (final f in (json['script']! as Map).values)
        'src/$f': 'function execute(i) { return i; }',
    });
    await rows.switchPackage(row.installId, draftOf(package, 'v3-2000'));
    await settle();
    expect(drops, isEmpty);
    expect(watcher.view(row.installId)!.manifestHosts, {
      'a.example.com',
      'new.example.com',
    });
    expect(watcher.view(row.installId)!.installedAt, row.installedAt);
  });

  test('an unrelated write calls nothing', () async {
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(rows, onDrop: drops.add);
    await watcher.ready;
    await installStreaming(
      rows,
      installId: testInstallId(2),
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'second',
      ),
      manifest: manifest(['b.example.com']),
    );
    await settle();
    expect(drops, isEmpty);
    expect(watcher.view(row.installId), isNotNull);
    expect(watcher.view(testInstallId(2)), isNotNull);
  });

  test('a stream error keeps the last snapshot', () async {
    final fake = _Rows(db);
    final row = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    watcher = InstallWatcher(fake, onDrop: drops.add);
    fake.feed.add(await rows.live());
    await watcher.ready;
    fake.feed.addError(StateError('boom'));
    await settle();
    expect(drops, isEmpty);
    expect(watcher.view(row.installId), isNotNull);
    fake.feed.add(const []);
    await until(() => drops.length == 1, what: 'the drop after the error');
    expect(drops, [row.installId]);
    await fake.feed.close();
  });

  test('a drop handler that throws does not stop the others', () async {
    final a = await installStreaming(
      rows,
      manifest: manifest(['a.example.com']),
    );
    final b = await installStreaming(
      rows,
      installId: testInstallId(2),
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'second',
      ),
      manifest: manifest(['b.example.com']),
    );
    watcher = InstallWatcher(
      rows,
      onDrop: (id) {
        drops.add(id);
        throw StateError('x');
      },
    );
    await watcher.ready;
    await rows.transaction(() async {
      await rows.remove(a.installId);
      await rows.remove(b.installId);
    });
    expect(drops, isEmpty);
    await until(() => drops.length == 2, what: 'both drops');
    expect(drops.toSet(), {a.installId, b.installId});
  });
}
