import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/media/domain/track_playable.dart';

import 'support/test_db.dart';

void main() {
  late AppDatabase db;
  late int local;
  late int removed;
  late int disabled;
  late int plugin;

  setUp(() async {
    db = openTestDb();
    local = await addSource(db, name: 'local');
    removed = await addSource(db, name: 'removed');
    disabled = await addSource(db, name: 'disabled');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'plugin');
    for (final s in [local, removed, disabled]) {
      await addMount(db, s, root: '/m/$s');
    }
    await addTrack(db, local, locator: 'present.flac');
    await addTrack(
      db,
      local,
      locator: 'missing.flac',
      status: TrackStatus.missing,
    );
    await addTrack(db, removed, locator: 'removed.flac');
    await addTrack(db, disabled, locator: 'disabled.flac');
    await addTrack(db, plugin, locator: 'remote-1', status: TrackStatus.remote);
  });
  tearDown(() => db.close());

  Future<Set<String>> typed() async => {
    for (final t in await (db.select(db.tracks)..where(isVisibleTrack)).get())
      t.locator,
  };

  Future<Set<String>> sql() async => {
    for (final r
        in await db
            .customSelect(
              'SELECT t.locator FROM tracks t WHERE ${visibleTrackWhere('t')}',
            )
            .get())
      r.read<String>('locator'),
  };

  test('only present rows are visible; remote never is', () async {
    expect(await typed(), {'present.flac', 'removed.flac', 'disabled.flac'});
  });

  test(
    'the SQL play rule agrees with isPlayableTrack for every status',
    () async {
      await addTrack(
        db,
        local,
        locator: 'hidden.flac',
        status: TrackStatus.hidden,
      );
      final byStatus = {
        TrackStatus.present: TrackAvailability.present,
        TrackStatus.missing: TrackAvailability.missing,
        TrackStatus.hidden: TrackAvailability.hidden,
        TrackStatus.remote: TrackAvailability.remote,
      };
      final rows = await db
          .customSelect(
            'SELECT t.locator, t.status, ${playableTrackWhere('t')} AS ok '
            'FROM tracks t',
          )
          .get();
      final seen = <String>{};
      expect(rows, isNotEmpty);
      for (final r in rows) {
        final status = r.read<String>('status');
        seen.add(status);
        final info = TrackInfo(
          id: const TrackId(1),
          title: 't',
          status: byStatus[status]!,
          relPath: 'x',
        );
        expect(r.read<bool>('ok'), isPlayableTrack(info), reason: status);
      }
      expect(seen, byStatus.keys.toSet());
    },
  );

  test('playableTrackWhere rejects a bad alias', () {
    expect(() => playableTrackWhere('t; DROP'), throwsArgumentError);
  });

  test('savableTrackWhere takes Library and non-dup-hidden remote rows, '
      'never excluded local files or hidden/missing/dup rows', () async {
    final excludedId = await addTrack(db, local, locator: 'excluded.flac');
    await db.customStatement(
      'UPDATE tracks SET excluded_at = 1000 WHERE id = ?',
      [excludedId],
    );
    await addTrack(
      db,
      local,
      locator: 'hidden.flac',
      status: TrackStatus.hidden,
    );
    final dupLocal = await addTrack(db, local, locator: 'dup-local.flac');
    await db.customStatement('UPDATE tracks SET dup_hidden = 1 WHERE id = ?', [
      dupLocal,
    ]);
    final remoteLib = await addTrack(
      db,
      plugin,
      locator: 'remote-lib',
      status: TrackStatus.remote,
    );
    await db.customStatement('UPDATE tracks SET in_library = 1 WHERE id = ?', [
      remoteLib,
    ]);
    final dupRemote = await addTrack(
      db,
      plugin,
      locator: 'remote-dup',
      status: TrackStatus.remote,
    );
    await db.customStatement('UPDATE tracks SET dup_hidden = 1 WHERE id = ?', [
      dupRemote,
    ]);

    Future<Set<String>> locators(String where) async => {
      for (final r
          in await db
              .customSelect('SELECT t.locator FROM tracks t WHERE $where')
              .get())
        r.read<String>('locator'),
    };

    final savable = await locators(savableTrackWhere('t'));
    expect(savable, {
      'present.flac',
      'removed.flac',
      'disabled.flac',
      'remote-1',
      'remote-lib',
    });
    // Unlike playableTrackWhere, excluded local files are never savable.
    final playable = await locators(
      '${playableTrackWhere('t')} AND t.dup_hidden = 0',
    );
    expect(playable, contains('excluded.flac'));
    expect(savable, isNot(contains('excluded.flac')));
    expect(savable, isNot(contains('missing.flac')));
    expect(savable, isNot(contains('hidden.flac')));
    expect(savable, isNot(contains('dup-local.flac')));
    expect(savable, isNot(contains('remote-dup')));
    expect(() => savableTrackWhere('t; DROP'), throwsArgumentError);
  });

  test('removing a source or disabling a mount hides its tracks', () async {
    await removeSource(db, removed, 2000);
    await setMountEnabled(db, disabled, false, 2000);
    expect(await typed(), {'present.flac'});
  });

  test('the useIndex: false form keeps the same rows', () async {
    await addTrack(
      db,
      local,
      locator: 'hidden.flac',
      status: TrackStatus.hidden,
    );
    await addTrack(db, local, locator: 'dup.flac');
    await db.customStatement(
      "UPDATE tracks SET dup_hidden = 1 WHERE locator = 'dup.flac'",
    );
    Future<Set<String>> plain(bool useIndex) async => {
      for (final r
          in await db
              .customSelect(
                'SELECT t.locator FROM tracks t WHERE '
                "${visibleTrackWhere('t', useIndex: useIndex)}",
              )
              .get())
        r.read<String>('locator'),
    };
    final withIndex = await plain(true);
    expect(await plain(false), withIndex);
    expect(withIndex, await typed());
    expect(withIndex, isNot(contains('hidden.flac')));
    expect(withIndex, isNot(contains('missing.flac')));
    expect(withIndex, isNot(contains('dup.flac')));
    expect(visibleTrackWhere('t', useIndex: false), '+t.lib = 1');
    expect(visibleTrackWhere('t'), 't.lib = 1');
  });

  test(
    'localFileWhere keeps present rows only, and rejects a bad alias',
    () async {
      final onlineId = await addTrack(
        db,
        plugin,
        locator: 'remote-2',
        status: TrackStatus.remote,
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 1 WHERE id = ?',
        [onlineId],
      );
      Future<Set<String>> locators(String where) async => {
        for (final r
            in await db
                .customSelect('SELECT t.locator FROM tracks t WHERE $where')
                .get())
          r.read<String>('locator'),
      };
      expect(await locators(visibleTrackWhere('t')), contains('remote-2'));
      expect(await locators(localFileWhere('t')), {
        'present.flac',
        'removed.flac',
        'disabled.flac',
      });
      expect(() => localFileWhere('t; DROP'), throwsArgumentError);
    },
  );

  test('SQL and typed forms return the same rows', () async {
    expect(await sql(), await typed());
    await removeSource(db, removed, 2000);
    expect(await sql(), await typed());
  });

  test('a typed watch re-emits after a mount is disabled', () async {
    final seen = <int>[];
    final sub = (db.select(
      db.tracks,
    )..where(isVisibleTrack)).watch().listen((rows) => seen.add(rows.length));
    await pumpEventQueue();
    await setMountEnabled(db, disabled, false, 2000);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [3, 2]);
  });

  test('the SQL form is a plain comparison usable with variables', () async {
    final rows = await db
        .customSelect(
          'SELECT count(*) AS n FROM tracks t WHERE ${visibleTrackWhere('t')} AND t.source_id = ?',
          variables: [Variable.withInt(local)],
        )
        .getSingle();
    expect(rows.read<int>('n'), 1);
  });

  test('an alias that is not an identifier is rejected', () {
    for (final bad in ['', 't; DROP TABLE tracks', 'a b', '1t', 't.x', '"t"']) {
      expect(() => visibleTrackWhere(bad), throwsArgumentError, reason: bad);
    }
  });
}
