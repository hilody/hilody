import 'dart:async';

import 'package:drift/drift.dart' show UpdateKind, Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';

import '../../support/async_settle.dart';
import '../tracks/tracks_test_support.dart';
import 'cover_cache_support.dart';
import 'held_file_ops.dart';

/// A kept cover can never be downloaded again, so every doubt (a failed read,
/// a plugin that cannot be read, a state not known yet) keeps it.
void main() {
  final rig = CoverCacheRig()..install();
  late HeldFileOps ops;

  // Two pairs of 604 + 604 bytes fit; the third makes the live side evict.
  const smallCap = 2500;

  setUp(() => ops = HeldFileOps());
  tearDown(() => ops.openAll());

  String itemOf(String itemId) => remoteCoverItemKey(rig.ref(itemId));

  Set<String> itemsIn(String group) => {
    for (final n in rig.onDisk()[group] ?? const <String>[])
      if (parseCoverFileName(n) != null) parseCoverFileName(n)!.itemKey,
  };

  Future<RemoteCoverFiles> store(String itemId, {int seed = 1}) async {
    rig.up.put('/c$seed.jpg', jpegBytes(600, seed));
    return await rig.fetch(rig.ref(itemId, path: '/c$seed.jpg'))
        as RemoteCoverFiles;
  }

  Future<void> seen() => until(
    () => rig.cache.groupOf(rig.installId).isNotEmpty,
    what: 'the plugin to be live',
  );

  /// Removes the plugin and waits for the one `CoverPurged` of its folder.
  Future<void> removeAndWait({bool idle = true}) async {
    final group = rig.liveGroup;
    final events = <RemoteCoverChange>[];
    final sub = rig.cache.changes.listen(events.add);
    await rig.rows.remove(rig.installId);
    await until(
      () => events.whereType<CoverPurged>().any((p) => p.group == group),
      what: 'the folder work after the removal',
    );
    await sub.cancel();
    if (idle) await rig.cache.whenIdle();
  }

  /// A file plugin of its own, with [count] covers browsed in its folder.
  Future<void> browseOther(int count, {int firstSeed = 20}) async {
    for (var i = 0; i < count; i++) {
      await store('other-$i', seed: firstSeed + i);
      rig.clock.advance(const Duration(seconds: 1));
    }
  }

  test('a folder that cannot be listed at start is left whole', () async {
    rig.start(fileOps: ops);
    await rig.saveSong('saved');
    await store('saved');
    await store('browsed', seed: 2);
    final group = rig.liveGroup;
    await rig.cache.close();
    await rig.rows.remove(rig.installId);
    ops.failList = (path) => path.endsWith(group);

    rig.start(fileOps: ops);
    await rig.cache.whenIdle();

    expect(itemsIn(group), {itemOf('saved'), itemOf('browsed')});
    expect(rig.onDisk().keys, [group]);
  });

  test(
    'a failed live check keeps the removed folder sealed and kept',
    () async {
      rig.start(fileOps: ops, capBytes: smallCap);
      final repoId = rig.installId;
      await rig.saveSong('saved');
      await store('saved');
      final removed = rig.liveGroup;
      final savedItem = itemOf('saved');
      rig.clock.advance(const Duration(seconds: 1));
      rig.rows.liveByIdThrows = true;
      await removeAndWait();
      rig.rows.liveByIdThrows = false;

      rig.row = await rig.installRow(
        source: const PluginSource.file('o.zip'),
        id: fileId('Other'),
      );
      await seen();
      await browseOther(4);

      expect(itemsIn(removed), {savedItem});
      final song = await rig.fetch(
        RemoteCoverRef(
          installId: repoId,
          kind: RemoteCoverKind.track,
          itemId: 'saved',
        ),
      );
      expect(song, isA<RemoteCoverFiles>());
    },
  );

  test(
    'a failed read at start leaves a removed folder out of the live cap',
    () async {
      rig.start(fileOps: ops, capBytes: smallCap);
      final repoId = rig.installId;
      await rig.saveSong('saved');
      await store('saved');
      final removed = rig.liveGroup;
      final savedItem = itemOf('saved');
      await rig.cache.close();
      await rig.rows.remove(repoId);
      rig.clock.advance(const Duration(seconds: 1));
      rig.row = await rig.installRow(
        source: const PluginSource.file('o.zip'),
        id: fileId('Other'),
      );
      rig.rows.liveThrows = true;

      rig.start(fileOps: ops, capBytes: smallCap);
      await rig.cache.whenIdle();
      await seen();
      await browseOther(4);

      expect(itemsIn(removed), {savedItem});
    },
  );

  test(
    'the sweep leaves a folder whose plugin saved a song since the start',
    () async {
      rig.start(fileOps: ops);
      final repoId = rig.installId;
      await store('repo-browsed');
      final repoGroup = rig.liveGroup;
      rig.row = await rig.installRow(
        source: const PluginSource.file('a.zip'),
        id: fileId('Audius'),
      );
      await rig.saveSong('file-saved');
      await store('file-saved', seed: 2);
      await store('file-browsed', seed: 3);
      final fileInstall = rig.installId;
      await rig.cache.close();
      await rig.rows.remove(repoId);
      await rig.rows.remove(fileInstall);
      final reached = Completer<void>();
      final release = ops.gate();
      ops.before = (op, path) async {
        if (op == 'delete' && !reached.isCompleted) {
          reached.complete();
          await release.passed;
        }
      };

      rig.start(fileOps: ops);
      await reached.future;
      // While the first trim is held: the repository plugin comes back, saves
      // a song with its cover, and is removed again.
      rig.row = await rig.installRow(id: repoId);
      await seen();
      await rig.saveSong('repo-saved');
      final savedItem = itemOf('repo-saved');
      await store('repo-saved', seed: 4);
      await removeAndWait(idle: false);
      release.open();
      await rig.cache.whenIdle();

      expect(itemsIn(repoGroup), contains(savedItem));
    },
  );

  test(
    'removing a plugin whose manifest does not parse trims its folder',
    () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      final group = rig.liveGroup;
      await rig.db.customUpdate(
        'UPDATE plugins SET manifest_json = ?, updated_at = updated_at + 1 '
        'WHERE install_id = ?',
        variables: [Variable<String>('{'), Variable<String>(rig.installId)],
        updates: {rig.db.plugins},
        updateKind: UpdateKind.update,
      );
      await until(
        () => rig.cache.groupOf(rig.installId).isEmpty,
        what: 'the manifest to stop parsing',
      );

      await removeAndWait();

      expect(itemsIn(group), {itemOf('saved')});
    },
  );

  test(
    'a card and a saved song of one live file plugin share one request',
    () async {
      rig.row = await rig.installRow(
        source: const PluginSource.file('a.zip'),
        id: fileId('Audius'),
      );
      rig.start(fileOps: ops);
      await rig.saveSong('song');
      await seen();
      rig.up.put('/c1.jpg', jpegBytes(600, 1));

      final both = await Future.wait([
        rig.fetch(rig.ref('song', path: '/c1.jpg')),
        rig.fetch(rig.songRef('song', account: rig.account, path: '/c1.jpg')),
      ]);

      expect(
        (both[0] as RemoteCoverFiles).thumbPath,
        (both[1] as RemoteCoverFiles).thumbPath,
      );
      expect(rig.up.hits('/c1.jpg'), 1);
    },
  );

  test('a cover on screen is never empty across the removal', () async {
    rig.start(fileOps: ops);
    await rig.saveSong('saved');
    await store('saved');
    await rig.cache.whenIdle();
    final container = ProviderContainer(
      overrides: [remoteCoversProvider.overrideWithValue(rig.cache)],
    );
    addTearDown(container.dispose);
    final request = (ref: rig.songRef('saved'), urgent: false);
    final states = <AsyncValue<RemoteCoverResult>>[];
    container.listen(
      remoteCoverProvider(request),
      (_, next) => states.add(next),
      fireImmediately: true,
    );
    await until(
      () => states.any((s) => s.value is RemoteCoverFiles),
      what: 'the cover to show',
    );

    await removeAndWait();
    await pumpEventQueue();

    final afterFirst = states.skipWhile((s) => s.value is! RemoteCoverFiles);
    expect(afterFirst, isNotEmpty);
    expect(afterFirst.every((s) => s.value is RemoteCoverFiles), isTrue);
  });

  test('a live plugin whose row cannot be read gets no download into a '
      'closed folder', () async {
    rig.start(fileOps: ops);
    await rig.saveSong('saved');
    await store('saved');
    await removeAndWait();
    rig.row = await rig.installRow();
    await seen();
    rig.rows.liveByIdThrows = true;
    final requests = rig.up.requests.length;
    rig.up.put('/new.jpg', jpegBytes(600, 9));

    final result = await rig.fetch(rig.ref('new', path: '/new.jpg'));

    rig.rows.liveByIdThrows = false;
    expect(result, isA<RemoteCoverNone>());
    expect((result as RemoteCoverNone).retryAt, isNotNull);
    expect(rig.up.requests.length, requests);
  });
}
