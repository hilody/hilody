import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdateQuery, Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/scan/scan_writer.dart';
import 'package:kanaru/src/library/data/scan/track_row_builder.dart';
import 'package:kanaru/src/library/domain/scan/scan_diff.dart';
import 'package:kanaru/src/library/domain/scan/scan_folder.dart';
import 'package:kanaru/src/library/domain/scan/scan_versions.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/library/domain/tags/extra_tags.dart';

import '../../database/support/test_db.dart';
import 'support/scan_fixtures.dart';

SnapshotWrite _snap(ScanFolder folder, String locator, TagRead read) =>
    SnapshotWrite(
      buildTrackRow(
        folder: folder,
        file: listed(locator),
        read: read,
        now: scanNow,
      ),
    );

SnapshotWrite _snapStored(ScanFolder folder, String locator, TagRead read) =>
    SnapshotWrite(
      buildTrackRow(
        folder: folder,
        file: listed(locator),
        read: read,
        now: scanNow,
        stored: StoredTrackRow(
          id: 1,
          locator: locator,
          status: 'present',
          hasDetails: true,
        ),
      ),
    );

void main() {
  late AppDatabase db;
  late ScanFolder folder;
  setUp(() async {
    db = openTestDb();
    folder = await addScanFolder(db);
  });
  tearDown(() => db.close());

  test('writes snapshot, artists and details in one go', () async {
    final out = await writeBatch(db, folder.sourceId, [
      _snap(
        folder,
        'a.mp3',
        tagged(
          'A',
          fields: const TagFields(title: 'A', artists: ['X; Y'], comment: 'c'),
        ),
      ),
    ]);
    expect(out.sourceGone, isFalse);
    final t = await trackAt(db, folder.sourceId, 'a.mp3');
    expect(out.snapshotIds, [t.id]);
    expect(await artistKeysOf(db, t.id), ['x', 'y']);
    final d = await (db.select(db.trackDetails)).getSingle();
    expect(d.comment, 'c');
  });

  test('more than 64 items is a programming error', () {
    final items = [
      for (var i = 0; i < 65; i++) _snap(folder, 'f$i.mp3', tagged('x')),
    ];
    expect(() => writeBatch(db, folder.sourceId, items), throwsArgumentError);
  });

  test('a removed source writes nothing', () async {
    await removeSource(db, folder.sourceId, 1);
    final out = await writeBatch(db, folder.sourceId, [
      _snap(folder, 'a.mp3', tagged('A')),
    ]);
    expect(out.sourceGone, isTrue);
    expect(await db.select(db.tracks).get(), isEmpty);
  });

  test('a disabled mount writes nothing', () async {
    await setMountEnabled(db, folder.sourceId, false, 1);
    final out = await writeBatch(db, folder.sourceId, [
      _snap(folder, 'a.mp3', tagged('A')),
    ]);
    expect(out.sourceGone, isTrue);
    expect(await db.select(db.tracks).get(), isEmpty);
  });

  test(
    'a transient error on a new file stores a filename-only row to retry',
    () async {
      await writeBatch(db, folder.sourceId, [
        _snap(folder, 'stem.mp3', failed('timeout', transient: true)),
      ]);
      final t = await trackAt(db, folder.sourceId, 'stem.mp3');
      expect(t.title, 'stem');
      expect(t.tagsVersion, 0);
      expect(t.mtimeMs, isNull);
      expect(t.sizeBytes, isNull);
      expect(t.revision, isNull);
      expect(t.scanError, 'timeout');
    },
  );

  test('a permanent error bumps tags_version and records the file', () async {
    await writeBatch(db, folder.sourceId, [
      _snap(folder, 'bad.mp3', failed('corrupt', transient: false)),
    ]);
    final t = await trackAt(db, folder.sourceId, 'bad.mp3');
    expect(t.tagsVersion, tagsPassVersion);
    expect(t.mtimeMs, 10);
    expect(t.revision, '10:100');
    expect(t.scanError, 'corrupt');
  });

  test('a sidecar is added, changed and removed', () async {
    await writeBatch(db, folder.sourceId, [
      _snap(folder, 'a.mp3', tagged('A')),
    ]);
    final id = (await trackAt(db, folder.sourceId, 'a.mp3')).id;
    Future<TrackDetail?> details() => (db.select(
      db.trackDetails,
    )..where((d) => d.trackId.equals(id))).getSingleOrNull();
    expect(await details(), isNull);

    await writeBatch(db, folder.sourceId, [
      LrcWrite(
        trackId: id,
        details: const DetailsPatch(lrcLocator: 'a.lrc', lrcRevision: '1:2'),
      ),
    ]);
    expect((await details())!.lrcLocator, 'a.lrc');

    await writeBatch(db, folder.sourceId, [
      LrcWrite(
        trackId: id,
        details: const DetailsPatch(lrcLocator: 'a.lrc', lrcRevision: '3:4'),
      ),
    ]);
    expect((await details())!.lrcRevision, '3:4');

    await writeBatch(db, folder.sourceId, [
      LrcWrite(
        trackId: id,
        details: const DetailsPatch(lrcLocator: null, lrcRevision: null),
      ),
    ]);
    final cleared = (await details())!;
    expect(cleared.lrcLocator, isNull);
    expect(cleared.lrcRevision, isNull);
  });

  test(
    'extra tags are written, kept by a sidecar update, cleared by a read',
    () async {
      const withBoth = TagFields(
        title: 'A',
        comment: 'c',
        releaseDate: '2018-03-15',
        description: 'About',
      );
      await writeBatch(db, folder.sourceId, [
        _snap(folder, 'a.mp3', tagged('A', fields: withBoth)),
      ]);
      final t = await trackAt(db, folder.sourceId, 'a.mp3');
      var d = await (db.select(db.trackDetails)).getSingle();
      expect(
        decodeExtraTags(d.extraTags),
        const ExtraTags(releaseDate: '2018-03-15', description: 'About'),
      );

      await writeBatch(db, folder.sourceId, [
        LrcWrite(
          trackId: t.id,
          details: const DetailsPatch(lrcLocator: 'a.lrc', lrcRevision: '1:2'),
        ),
      ]);
      d = await (db.select(db.trackDetails)).getSingle();
      expect(decodeExtraTags(d.extraTags).description, 'About');
      expect(d.lrcLocator, 'a.lrc');

      // DESCRIPTION removed from the file: only the date is left.
      await writeBatch(db, folder.sourceId, [
        _snapStored(
          folder,
          'a.mp3',
          tagged(
            'A',
            fields: const TagFields(
              title: 'A',
              comment: 'c',
              releaseDate: '2018-03-15',
            ),
          ),
        ),
      ]);
      d = await (db.select(db.trackDetails)).getSingle();
      final json = jsonDecode(d.extraTags!) as Map;
      expect(json.containsKey('description'), isFalse);
      expect(d.comment, 'c');

      // Date gone too: NULL, comment kept.
      await writeBatch(db, folder.sourceId, [
        _snapStored(
          folder,
          'a.mp3',
          tagged(
            'A',
            fields: const TagFields(title: 'A', comment: 'c'),
          ),
        ),
      ]);
      d = await (db.select(db.trackDetails)).getSingle();
      expect(d.extraTags, isNull);
      expect(d.comment, 'c');
    },
  );

  test('a sidecar update keeps the stored comment', () async {
    await writeBatch(db, folder.sourceId, [
      _snap(
        folder,
        'a.mp3',
        tagged(
          'A',
          fields: const TagFields(title: 'A', comment: 'keep'),
        ),
      ),
    ]);
    final id = (await trackAt(db, folder.sourceId, 'a.mp3')).id;
    await writeBatch(db, folder.sourceId, [
      LrcWrite(
        trackId: id,
        details: const DetailsPatch(lrcLocator: 'a.lrc', lrcRevision: '1:2'),
      ),
    ]);
    final d = await (db.select(db.trackDetails)).getSingle();
    expect(d.comment, 'keep');
    expect(d.lrcLocator, 'a.lrc');
  });

  test(
    'a failing row is isolated: the others are written, the bad one counted',
    () async {
      // Two rows with the same locator but a clashing uid would be one row; a
      // row that breaks a CHECK (language_detected 2) fails on its own.
      final good = _snap(folder, 'good.mp3', tagged('Good'));
      final bad = SnapshotWrite(
        BuiltTrack(
          row: _snap(
            folder,
            'bad.mp3',
            tagged('Bad'),
          ).built.row.copyWith(languageDetected: const Value(2)),
          names: const TrackNames({}),
        ),
      );
      final out = await writeBatchSafely(db, folder.sourceId, [good, bad]);
      expect(out.failed, 1);
      expect(out.ids.length, 2);
      expect(out.ids.first, isNotNull);
      expect(out.ids.last, isNull);
      expect(await maybeTrackAt(db, folder.sourceId, 'good.mp3'), isNotNull);
      expect(await maybeTrackAt(db, folder.sourceId, 'bad.mp3'), isNull);
    },
  );

  test(
    'a database that refuses rows is reported as systemic after 3 failures',
    () async {
      await db.customStatement(
        'CREATE TRIGGER no_inserts BEFORE INSERT ON tracks '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      );
      final items = [
        for (var i = 0; i < 10; i++) _snap(folder, 'f$i.mp3', tagged('x')),
      ];
      final out = await writeBatchSafely(db, folder.sourceId, items);
      expect(out.systemic, isTrue);
      expect(out.failed, 3);
    },
  );

  test('a programming error is rethrown, not retried', () async {
    final bad = SnapshotWrite(
      BuiltTrack(
        row: _snap(
          folder,
          'a.mp3',
          tagged('A'),
        ).built.row.copyWith(titleSearch: const Value.absent()),
        names: const TrackNames({}),
      ),
    );
    expect(writeBatchSafely(db, folder.sourceId, [bad]), throwsArgumentError);
  });

  test('one bad row alone is a row failure, not a database failure', () async {
    final bad = SnapshotWrite(
      BuiltTrack(
        row: _snap(
          folder,
          'bad.mp3',
          tagged('Bad'),
        ).built.row.copyWith(languageDetected: const Value(2)),
        names: const TrackNames({}),
      ),
    );
    final out = await writeBatchSafely(db, folder.sourceId, [bad]);
    expect(out.failed, 1);
    expect(out.systemic, isFalse);
    expect(out.sourceGone, isFalse);
  });

  group('name lists', () {
    SnapshotWrite snapNames(String locator, TagFields f) =>
        _snap(folder, locator, tagged('x', fields: f));

    Future<List<String>> keysOf(String table, String col, int id) async {
      final rows = await db
          .customSelect(
            'SELECT $col AS k FROM $table WHERE track_id = ? ORDER BY position',
            variables: [Variable.withInt(id)],
          )
          .get();
      return [for (final r in rows) r.read<String>('k')];
    }

    test('an invisible-only artist and genre do not abort the batch', () async {
      final out = await writeBatch(db, folder.sourceId, [
        snapNames('a.mp3', const TagFields(title: 'A', artists: ['X'])),
        snapNames(
          'b.mp3',
          const TagFields(title: 'B', artists: ['\u200b'], genres: ['\u200b']),
        ),
        snapNames('c.mp3', const TagFields(title: 'C', artists: ['Z'])),
      ]);
      expect(out, isNotNull);
      final b = await trackAt(db, folder.sourceId, 'b.mp3');
      await trackAt(db, folder.sourceId, 'a.mp3');
      await trackAt(db, folder.sourceId, 'c.mp3');
      expect(await keysOf('track_artists', 'artist_key', b.id), isEmpty);
      expect(await keysOf('track_genres', 'genre_key', b.id), isEmpty);
    });

    test('composers and genres are written with the track', () async {
      await writeBatch(db, folder.sourceId, [
        snapNames(
          'a.mp3',
          const TagFields(
            title: 'A',
            composers: ['Calvin Harris', 'Dua Lipa'],
            genres: ['Rock; Pop'],
          ),
        ),
      ]);
      final t = await trackAt(db, folder.sourceId, 'a.mp3');
      expect(await keysOf('track_composers', 'composer_key', t.id), [
        'calvin harris',
        'dua lipa',
      ]);
      expect(await keysOf('track_genres', 'genre_key', t.id), ['rock', 'pop']);
      expect(t.composerSearch, 'calvin harris dua lipa');
    });

    test(
      'album owners are written with the track, only with an album',
      () async {
        await writeBatch(db, folder.sourceId, [
          snapNames(
            'a.mp3',
            const TagFields(
              title: 'A',
              album: 'X',
              albumArtists: ['Calvin Harris; Dua Lipa'],
            ),
          ),
          snapNames('b.mp3', const TagFields(title: 'B', albumArtists: ['Q'])),
        ]);
        final a = await trackAt(db, folder.sourceId, 'a.mp3');
        final b = await trackAt(db, folder.sourceId, 'b.mp3');
        expect(await keysOf('track_album_artists', 'artist_key', a.id), [
          'calvin harris',
          'dua lipa',
        ]);
        expect(
          await keysOf('track_album_artists', 'artist_key', b.id),
          isEmpty,
        );
      },
    );

    test('a locator listed twice in one batch writes its lists once', () async {
      await writeBatch(db, folder.sourceId, [
        snapNames(
          'a.mp3',
          const TagFields(title: 'A', genres: ['Rock'], composers: ['X']),
        ),
        snapNames(
          'a.mp3',
          const TagFields(title: 'A', genres: ['Jazz'], composers: ['Y']),
        ),
      ]);
      final t = await trackAt(db, folder.sourceId, 'a.mp3');
      expect(await keysOf('track_genres', 'genre_key', t.id), ['jazz']);
      expect(await keysOf('track_composers', 'composer_key', t.id), ['y']);
    });

    test('a rewrite replaces the old lists', () async {
      await writeBatch(db, folder.sourceId, [
        snapNames(
          'a.mp3',
          const TagFields(title: 'A', genres: ['Rock'], composers: ['X']),
        ),
      ]);
      await writeBatch(db, folder.sourceId, [
        snapNames('a.mp3', const TagFields(title: 'A', genres: ['Jazz'])),
      ]);
      final t = await trackAt(db, folder.sourceId, 'a.mp3');
      expect(await keysOf('track_genres', 'genre_key', t.id), ['jazz']);
      expect(await keysOf('track_composers', 'composer_key', t.id), isEmpty);
    });

    test('a re-read updates changed lists and keeps unchanged ones', () async {
      const same = TagFields(title: 'S', genres: ['Rock'], composers: ['X']);
      await writeBatch(db, folder.sourceId, [
        snapNames('s.mp3', same),
        snapNames(
          'c.mp3',
          const TagFields(title: 'C', genres: ['Rock'], composers: ['X']),
        ),
      ]);
      final s0 = await trackAt(db, folder.sourceId, 's.mp3');
      final c0 = await trackAt(db, folder.sourceId, 'c.mp3');
      // A rewrite of an unchanged list would insert its rows again.
      await db.customStatement('CREATE TABLE touched (track_id INTEGER)');
      await db.customStatement(
        'CREATE TRIGGER touch AFTER INSERT ON track_genres '
        'BEGIN INSERT INTO touched VALUES (new.track_id); END',
      );
      await writeBatch(db, folder.sourceId, [
        snapNames('s.mp3', same),
        snapNames(
          'c.mp3',
          const TagFields(
            title: 'C',
            genres: ['Jazz', 'Pop'],
            composers: ['Y', 'Z'],
          ),
        ),
      ]);
      final touched = await db
          .customSelect(
            'SELECT COUNT(*) AS c FROM touched WHERE track_id = ?',
            variables: [Variable.withInt(s0.id)],
          )
          .getSingle();
      expect(touched.read<int>('c'), 0);
      expect(await keysOf('track_genres', 'genre_key', s0.id), ['rock']);
      expect(await keysOf('track_composers', 'composer_key', s0.id), ['x']);
      expect(await keysOf('track_genres', 'genre_key', c0.id), ['jazz', 'pop']);
      expect(await keysOf('track_composers', 'composer_key', c0.id), [
        'y',
        'z',
      ]);
    });

    test('a failing batch leaves no child rows', () async {
      final bad = SnapshotWrite(
        BuiltTrack(
          row: _snap(
            folder,
            'bad.mp3',
            tagged('Bad'),
          ).built.row.copyWith(languageDetected: const Value(2)),
          names: const TrackNames({}),
        ),
      );
      await expectLater(
        writeBatch(db, folder.sourceId, [
          snapNames('ok.mp3', const TagFields(title: 'O', genres: ['Rock'])),
          bad,
        ]),
        throwsA(anything),
      );
      expect(await db.select(db.trackGenres).get(), isEmpty);
    });

    test('one notification per table for a whole batch', () async {
      final hits = <String, int>{};
      final sub = db
          .tableUpdates(
            TableUpdateQuery.onAllTables([
              db.trackArtists,
              db.trackComposers,
              db.trackGenres,
            ]),
          )
          .listen((u) {
            for (final t in u) {
              hits[t.table] = (hits[t.table] ?? 0) + 1;
            }
          });
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await writeBatch(db, folder.sourceId, [
        for (var i = 0; i < 5; i++)
          snapNames(
            'f$i.mp3',
            TagFields(title: 'T$i', artists: ['A$i'], composers: ['C$i']),
          ),
      ]);
      await pumpEventQueue();
      expect(hits['track_artists'], 1);
      expect(hits['track_composers'], 1);
      expect(hits['track_genres'], 1);
    });

    test(
      'a new row gets no DELETE, an unchanged one none, a changed one does',
      () async {
        final log = StatementLog();
        final logged = openLoggedDb(log);
        addTearDown(logged.close);
        final f = await addScanFolder(logged);
        SnapshotWrite one(String l, [String t = 'x']) => _snap(
          f,
          l,
          tagged(
            t,
            fields: TagFields(title: t, artists: [t], genres: [t]),
          ),
        );
        await writeBatch(logged, f.sourceId, [one('a.mp3'), one('b.mp3')]);
        expect(log.updatesMatching('DELETE FROM track_'), 0);
        await writeBatch(logged, f.sourceId, [one('a.mp3')]);
        expect(log.updatesMatching('DELETE FROM track_'), 0);
        await writeBatch(logged, f.sourceId, [one('a.mp3', 'y')]);
        expect(log.updatesMatching('DELETE FROM track_'), 2);
      },
    );
  });
}
