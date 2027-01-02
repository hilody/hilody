import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/start_guard.dart';
import 'package:hilody/src/playback/domain/playable.dart';

import '../../database/support/test_db.dart';

const _live = 'live';
const _locked = 'locked';
const _gone = 'gone';

RemoteSources _sources() => RemoteSources({
  _live: const RemoteSourceEntry(
    name: 'Audius',
    live: true,
    account: null,
    locked: false,
  ),
  _locked: const RemoteSourceEntry(
    name: 'ZingMP3',
    live: true,
    account: null,
    locked: false,
  ),
  _gone: const RemoteSourceEntry(
    name: 'Old',
    live: false,
    account: null,
    locked: false,
  ),
});

RemoteTrackInfo _remote(String install) =>
    RemoteTrackInfo(sourceId: 1, installId: install, locator: 'x');

/// Rows by id: an install id = an online row, null = a local one, a missing
/// key = no row at all. Records every chunk it is asked for.
class _Rows {
  _Rows(this.rows);

  final Map<int, String?> rows;
  final chunks = <List<int>>[];

  Future<List<StartRow>> load(List<TrackId> ids) async {
    chunks.add([for (final id in ids) id.value]);
    return [
      for (final id in ids)
        if (rows.containsKey(id.value))
          (
            id: id,
            remote: rows[id.value] == null ? null : _remote(rows[id.value]!),
          ),
    ];
  }
}

List<TrackId> _ids(int n) => [for (var i = 1; i <= n; i++) TrackId(i)];

void main() {
  late int askedSources;
  Future<StartSources?> Function() sources([RemoteSources? value]) => () async {
    askedSources++;
    // The lock comes from the gate's ids, never from the row entries.
    return StartSources(sources: value ?? _sources(), locked: {_locked});
  };

  setUp(() => askedSources = 0);

  Future<StartRefusal?> run(
    Map<int, String?> rows, {
    int count = 4,
    int startIndex = 0,
    int chunkSize = 2,
    Future<StartSources?> Function()? from,
    _Rows? into,
  }) => checkStart(
    tracks: _ids(count),
    startIndex: startIndex,
    loadRows: (into ?? _Rows(rows)).load,
    sources: from ?? sources(),
    chunkSize: chunkSize,
  );

  group('refusal', () {
    test(
      'every song removed: refused with the first song and the count',
      () async {
        final refusal = await run({1: _gone, 2: _gone, 3: _gone, 4: _gone});
        expect(refusal, isNotNull);
        expect(refusal!.first, TrackId(1));
        expect(refusal.reason, UnplayableReason.sourceRemoved);
        expect(refusal.count, 4);
      },
    );

    test(
      'removed and locked mixed: refused, reason of the start song',
      () async {
        final rows = {1: _gone, 2: _locked, 3: _gone, 4: _locked};
        expect((await run(rows))!.reason, UnplayableReason.sourceRemoved);
        expect(
          (await run(rows, startIndex: 3))!.reason,
          UnplayableReason.proLocked,
        );
      },
    );

    test('a source nobody knows counts as removed', () async {
      expect(await run({1: 'never-installed', 2: _gone}, count: 2), isNotNull);
    });
  });

  group('let through', () {
    test('one playable song in the second chunk', () async {
      final rows = _Rows({1: _gone, 2: _gone, 3: _gone, 4: _live});
      expect(await run({}, into: rows), isNull);
      expect(rows.chunks, [
        [1, 2],
        [3, 4],
      ]);
    });

    test('stops at the first song that may play', () async {
      final rows = _Rows({1: _live, 2: _gone, 3: _gone, 4: _gone});
      expect(await run({}, into: rows), isNull);
      expect(rows.chunks, [
        [1, 2],
      ]);
    });

    test('the chunk of the start index is read first', () async {
      final rows = _Rows({1: _gone, 2: _gone, 3: _gone, 4: _gone, 5: _gone});
      await run({}, into: rows, count: 5, startIndex: 4);
      expect(rows.chunks, [
        [5],
        [1, 2],
        [3, 4],
      ]);
    });

    test(
      'a local song in the first chunk never waits for the sources',
      () async {
        expect(await run({1: _gone, 2: null, 3: _gone, 4: _gone}), isNull);
        expect(askedSources, 0);
      },
    );

    test('a local song in a later chunk lets it through', () async {
      expect(await run({1: _gone, 2: _gone, 3: _gone, 4: null}), isNull);
    });

    test('an id without a row lets it through', () async {
      expect(await run({1: _gone, 2: _gone, 3: _gone}), isNull);
      expect(await run({2: _gone, 3: _gone, 4: _gone}), isNull);
    });

    test('sources that did not load let it through', () async {
      final all = {1: _gone, 2: _gone, 3: _gone, 4: _gone};
      expect(await run(all, from: () async => null), isNull);
    });

    test('a lock the entries claim is no proof, the gate\'s ids are', () async {
      final claimed = RemoteSources({
        _live: const RemoteSourceEntry(
          name: 'Audius',
          live: true,
          account: null,
          locked: true,
        ),
      });
      expect(
        await run(
          {1: _live, 2: _live},
          count: 2,
          from: () async => StartSources(sources: claimed, locked: {}),
        ),
        isNull,
      );
      final refusal = await run(
        {1: _live, 2: _live},
        count: 2,
        from: () async => StartSources(sources: claimed, locked: {_live}),
      );
      expect(refusal!.reason, UnplayableReason.proLocked);
    });

    test('a loaded state without any streaming row means removed', () async {
      final refusal = await run(
        {1: _gone, 2: _gone},
        count: 2,
        from: () async =>
            StartSources(sources: RemoteSources({}), locked: const {}),
      );
      expect(refusal!.reason, UnplayableReason.sourceRemoved);
    });

    test('asks the sources once for a whole list', () async {
      await run({1: _gone, 2: _gone, 3: _gone, 4: _gone});
      expect(askedSources, 1);
    });

    test('a repeated song is read once', () async {
      final rows = _Rows({1: _gone});
      final ids = [TrackId(1), TrackId(1), TrackId(1)];
      final refusal = await checkStart(
        tracks: ids,
        startIndex: 1,
        loadRows: rows.load,
        sources: sources(),
      );
      expect(refusal!.count, 3);
      expect(rows.chunks, [
        [1],
      ]);
    });
  });

  test('a locked song that plays its copy lets the list through', () async {
    Future<StartRefusal?> guard(String install, {required bool plays}) =>
        checkStart(
          tracks: _ids(1),
          startIndex: 0,
          loadRows: _Rows({1: install}).load,
          sources: sources(),
          playsWhileLocked: (_) => plays,
        );

    expect(await guard(_locked, plays: true), isNull);
    expect(await guard(_locked, plays: false), isNotNull);
    // Only a lock: the song of a removed plugin has nothing to play.
    expect(await guard(_gone, plays: true), isNotNull);
  });

  test('a failed read is the caller\'s to handle', () {
    expect(
      checkStart(
        tracks: _ids(2),
        startIndex: 0,
        loadRows: (_) => throw StateError('db'),
        sources: sources(),
      ),
      throwsStateError,
    );
    expect(
      checkStart(
        tracks: _ids(1),
        startIndex: 0,
        loadRows: _Rows({1: _gone}).load,
        sources: () => throw StateError('rows'),
      ),
      throwsStateError,
    );
  });

  group('loadStartRows', () {
    late AppDatabase db;
    setUp(() => db = openTestDb());
    tearDown(() => db.close());

    test('online only for a remote row of a plugin source', () async {
      final plugin = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'inst-1',
      );
      final local = await addSource(db, root: '/music');
      final remote = await addTrack(
        db,
        plugin,
        locator: 'r1',
        status: TrackStatus.remote,
      );
      final file = await addTrack(db, local, locator: 'a.mp3');
      // A tombstoned plugin keeps its source row: its songs stay online rows.
      await db.customStatement(
        'UPDATE sources SET deleted_at = 5 WHERE id = $plugin',
      );

      final rows = await loadStartRows(db, [
        TrackId(remote),
        TrackId(file),
        TrackId(9999),
      ]);
      final byId = {for (final r in rows) r.id.value: r.remote};
      expect(byId.keys, {remote, file}, reason: 'no row, no entry');
      expect(byId[remote]!.installId, 'inst-1');
      expect(byId[remote]!.locator, 'r1');
      expect(byId[file], isNull);
    });

    test('a remote row whose source is no plugin is not online', () async {
      final other = await addSource(db, root: '/x');
      final odd = await addTrack(
        db,
        other,
        locator: 'r2',
        status: TrackStatus.remote,
      );
      final rows = await loadStartRows(db, [TrackId(odd)]);
      expect(rows.single.remote, isNull);
    });

    test('no ids, no query', () async {
      expect(await loadStartRows(db, const []), isEmpty);
    });
  });
}
