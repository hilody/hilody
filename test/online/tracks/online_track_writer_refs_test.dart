import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        QueryExecutor,
        QueryInterceptor,
        TableUpdateQuery,
        Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../library/scan/support/scan_fixtures.dart';
import '../../plugins/data/store_test_support.dart';
import 'tracks_test_support.dart';

RefEntry e(String id, String name) => RefEntry(id: id, name: name);

/// Records the largest argument list of any statement, and the argument
/// lists of the `track_details` writes.
class _ArgLog extends QueryInterceptor {
  int most = 0;
  final detailWrites = <int>[];

  void _see(String sql, List<Object?> args) {
    if (args.length > most) most = args.length;
    if (sql.startsWith('INSERT INTO track_details')) {
      detailWrites.add(args.length);
    }
  }

  @override
  Future<int> runInsert(QueryExecutor e, String sql, List<Object?> args) {
    _see(sql, args);
    return super.runInsert(e, sql, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor e,
    String sql,
    List<Object?> args,
  ) {
    _see(sql, args);
    return super.runSelect(e, sql, args);
  }
}

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late OnlineTrackWriter writer;
  final id = testInstallId();

  setUp(() async {
    db = openTestDb();
    rows = PluginRows(db, clock: () => 1000);
    writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      now: () => 1000,
    );
    await installStreaming(rows);
  });
  tearDown(() => db.close());

  /// `extra_tags` of the track stored under [locator] (any source), or the
  /// marker `'<no row>'` when it has no `track_details` row.
  Future<String?> blobOf(String locator) async {
    final r = await db
        .customSelect(
          'SELECT d.track_id AS d_id, d.extra_tags AS blob FROM tracks t '
          'LEFT JOIN track_details d ON d.track_id = t.id '
          'WHERE t.locator = ? ORDER BY t.id',
          variables: [Variable<String>(locator)],
        )
        .get();
    final row = r.first;
    return row.readNullable<int>('d_id') == null
        ? '<no row>'
        : row.readNullable<String>('blob');
  }

  Future<CardRefs> refsOf(String locator) async =>
      decodeCardRefs(await blobOf(locator));

  const eds = CardRef(id: 'artist-1', name: 'Ed Sheeran');
  const divide = CardRef(id: 'album-1', name: 'Divide');

  test(
    'a song saved with ids stores them; the track row is unchanged',
    () async {
      final ids = await writer.upsertCards(id, [
        track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
      ]);
      expect(
        await refsOf('t1'),
        CardRefs(
          artists: [e('artist-1', 'Ed Sheeran')],
          album: e('album-1', 'Divide'),
        ),
      );
      final t = await db
          .customSelect(
            'SELECT artist, album FROM tracks WHERE id = ?',
            variables: [Variable<int>(ids.single.value)],
          )
          .getSingle();
      expect(t.read<String>('artist'), 'Ed Sheeran');
      expect(t.read<String>('album'), 'Divide');
    },
  );

  test('a card with no ids creates no track_details row', () async {
    await writer.upsertCards(id, [
      track(
        't1',
        artist: 'Ed Sheeran',
        album: const CardRef(name: 'Divide'),
      ),
    ]);
    expect(await blobOf('t1'), '<no row>');
  });

  test('artists only keeps the stored album id', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    await writer.upsertCards(id, [
      track(
        't1',
        artist: 'Stormzy',
        artists: const [CardRef(id: 'artist-2', name: 'Stormzy')],
      ),
    ]);
    expect(
      await refsOf('t1'),
      CardRefs(
        artists: [e('artist-2', 'Stormzy')],
        album: e('album-1', 'Divide'),
      ),
    );
  });

  test('a renamed album without an id clears only the album ref', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    await writer.upsertCards(id, [
      track('t1', album: const CardRef(name: 'Multiply')),
    ]);
    expect(
      await refsOf('t1'),
      CardRefs(artists: [e('artist-1', 'Ed Sheeran')]),
    );
  });

  test('a changed artist text without ids clears only the artists', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    await writer.upsertCards(id, [track('t1', artist: 'Stormzy')]);
    expect(await refsOf('t1'), CardRefs(album: e('album-1', 'Divide')));
  });

  test('the same names without ids, or no names at all, keep both', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    final first = await blobOf('t1');
    await writer.upsertCards(id, [
      track(
        't1',
        artist: 'Ed Sheeran',
        album: const CardRef(name: 'Divide'),
      ),
    ]);
    expect(await blobOf('t1'), first);
    await writer.upsertCards(id, [track('t1')]);
    expect(await blobOf('t1'), first);
  });

  test(
    'clearing the last ref of a blob with no other key writes NULL',
    () async {
      await writer.upsertCards(id, [track('t1', artist: 'A', album: divide)]);
      await writer.upsertCards(id, [
        track('t1', album: const CardRef(name: 'Multiply')),
      ]);
      expect(await blobOf('t1'), isNull);
    },
  );

  test('a repeated card in one call follows the same rules', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    await writer.upsertCards(id, [
      track('t1', album: const CardRef(name: 'Multiply')),
      track(
        't1',
        album: const CardRef(id: 'album-2', name: 'Multiply'),
      ),
      track('t1', album: const CardRef(name: 'Multiply')),
      track(
        't2',
        artists: const [CardRef(id: 'x', name: 'X')],
      ),
      track('t2', artist: 'Someone Else'),
    ]);
    expect(
      await refsOf('t1'),
      CardRefs(
        artists: [e('artist-1', 'Ed Sheeran')],
        album: e('album-2', 'Multiply'),
      ),
    );
    expect(await refsOf('t2'), CardRefs.empty);
  });

  test('other keys of the blob stay and other columns are untouched', () async {
    final ids = await writer.upsertCards(id, [track('t1', artist: 'A')]);
    await db.customStatement(
      'INSERT INTO track_details (track_id, comment, extra_tags, lrc_locator, '
      'lrc_revision, cover_src) VALUES (?, ?, ?, ?, ?, ?)',
      [
        ids.single.value,
        'a comment',
        encodeExtraTags(releaseDate: '2017-03-03', description: 'About'),
        'lrc',
        'rev',
        'cover',
      ],
    );
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds]),
    ]);
    final d = await db.select(db.trackDetails).getSingle();
    expect(d.comment, 'a comment');
    expect(d.lrcLocator, 'lrc');
    expect(d.lrcRevision, 'rev');
    expect(d.coverSrc, 'cover');
    final tags = decodeExtraTags(d.extraTags);
    expect(tags.releaseDate, '2017-03-03');
    expect(tags.description, 'About');
    expect(decodeCardRefs(d.extraTags).artists, [e('artist-1', 'Ed Sheeran')]);
  });

  test('ids without artist text never leave refs that disagree', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds]),
    ]);
    final first = await blobOf('t1');
    await writer.upsertCards(id, [
      track(
        't1',
        artists: const [CardRef(id: 'artist-2', name: 'Stormzy')],
      ),
    ]);
    expect(await blobOf('t1'), first);
    // The same names: the ids are refreshed.
    await writer.upsertCards(id, [
      track(
        't1',
        artists: const [CardRef(id: 'artist-9', name: 'Ed Sheeran')],
      ),
    ]);
    expect(
      await refsOf('t1'),
      CardRefs(artists: [e('artist-9', 'Ed Sheeran')]),
    );
    // No text anywhere: the card's refs are taken.
    await writer.upsertCards(id, [
      track(
        't2',
        artists: const [CardRef(id: 'x', name: 'X')],
      ),
    ]);
    expect(await refsOf('t2'), CardRefs(artists: [e('x', 'X')]));
  });

  test('a blob that cannot be written back skips that song only', () async {
    final ids = await writer.upsertCards(id, [track('bad', artist: 'A')]);
    const broken = '{"v":1,"x":1e999}';
    await db.customStatement(
      'INSERT INTO track_details (track_id, extra_tags) VALUES (?, ?)',
      [ids.single.value, broken],
    );
    await writer.upsertCards(id, [
      track('bad', artist: 'B', artists: [eds]),
      track('good', artist: 'Ed Sheeran', artists: [eds]),
    ]);
    expect(await blobOf('bad'), broken);
    expect(
      await refsOf('good'),
      CardRefs(artists: [e('artist-1', 'Ed Sheeran')]),
    );
  });

  test('a blob of another version is left untouched', () async {
    final ids = await writer.upsertCards(id, [track('t1', artist: 'A')]);
    const foreign = '{"v":2,"online":"theirs"}';
    await db.customStatement(
      'INSERT INTO track_details (track_id, extra_tags) VALUES (?, ?)',
      [ids.single.value, foreign],
    );
    await writer.upsertCards(id, [
      track('t1', artist: 'B', artists: [eds], album: divide),
    ]);
    expect(await blobOf('t1'), foreign);
  });

  test('the same item id of another install is not touched', () async {
    final other = fileId('Other');
    await installStreaming(
      rows,
      installId: other,
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'other',
      ),
    );
    await writer.upsertCards(id, [
      track('t1', artist: 'Ed Sheeran', artists: [eds], album: divide),
    ]);
    await writer.upsertCards(other, [
      track(
        't1',
        artist: 'Someone',
        artists: const [CardRef(id: 'o', name: 'O')],
      ),
    ]);
    final blobs = [
      for (final r
          in await db
              .customSelect(
                'SELECT d.extra_tags AS b FROM tracks t JOIN track_details d '
                'ON d.track_id = t.id WHERE t.locator = ? ORDER BY t.id',
                variables: [Variable<String>('t1')],
              )
              .get())
        decodeCardRefs(r.read<String>('b')),
    ];
    expect(blobs, [
      CardRefs(
        artists: [e('artist-1', 'Ed Sheeran')],
        album: e('album-1', 'Divide'),
      ),
      CardRefs(artists: [e('o', 'O')]),
    ]);
  });

  group('notifications', () {
    late List<void> seen;
    setUp(() {
      seen = [];
      db
          .tableUpdates(TableUpdateQuery.onTableName('track_details'))
          .listen(seen.add);
    });

    test(
      'a write that changes a blob notifies once; an unchanged one never',
      () async {
        final card = track('t1', artist: 'A', artists: [eds], album: divide);
        await writer.upsertCards(id, [card]);
        await pumpEventQueue();
        expect(seen, hasLength(1));
        await writer.upsertCards(id, [card]);
        await writer.upsertCards(id, [track('t1')]);
        await writer.upsertCards(id, [track('t9', artist: 'No ids')]);
        await pumpEventQueue();
        expect(seen, hasLength(1));
      },
    );

    test('a rollback leaves no row and no notification', () async {
      await expectLater(
        writer.saveAsNewPlaylist(
          id,
          name: '  ',
          cards: [
            track('t1', artists: [eds], album: divide),
          ],
        ),
        throwsArgumentError,
      );
      await pumpEventQueue();
      expect(seen, isEmpty);
      expect(await db.select(db.trackDetails).get(), isEmpty);
      expect(await db.select(db.tracks).get(), isEmpty);
    });

    test('a failure after the refs were written undoes them', () async {
      await db.customStatement(
        'CREATE TRIGGER refuse_entries BEFORE INSERT ON playlist_entries '
        "BEGIN SELECT RAISE(ABORT, 'refused'); END",
      );
      await expectLater(
        writer.saveAsNewPlaylist(
          id,
          name: 'Mix',
          cards: [
            track('t1', artists: [eds]),
          ],
        ),
        throwsA(anything),
      );
      await pumpEventQueue();
      expect(seen, isEmpty);
      expect(await db.select(db.trackDetails).get(), isEmpty);
    });
  });

  test(
    '1000 cards through saveAsNewPlaylist: reads and writes in chunks',
    () async {
      final cards = [
        for (var i = 0; i < 1000; i++)
          track(
            'c$i',
            artist: 'Artist $i',
            artists: [CardRef(id: 'a$i', name: 'Artist $i')],
            album: CardRef(id: 'al$i', name: 'Album $i'),
          ),
      ];
      final out = await writer.saveAsNewPlaylist(id, name: 'Big', cards: cards);
      expect(out.trackCount, 1000);
      final rowsOut = await db.select(db.trackDetails).get();
      expect(rowsOut, hasLength(1000));
      expect(
        await refsOf('c999'),
        CardRefs(
          artists: [e('a999', 'Artist 999')],
          album: e('al999', 'Album 999'),
        ),
      );
      // The second write reads 1000 stored rows back and finds nothing to do.
      final before = [for (final r in rowsOut) r.extraTags];
      await writer.saveAsNewPlaylist(id, name: 'Again', cards: cards);
      final after = [
        for (final r in await db.select(db.trackDetails).get()) r.extraTags,
      ];
      expect(after, before);
    },
  );

  test('no statement binds more than 999 variables', () async {
    await db.close();
    final log = _ArgLog();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(log),
    );
    rows = PluginRows(db, clock: () => 1000);
    writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      now: () => 1000,
    );
    await installStreaming(rows);
    await writer.saveAsNewPlaylist(
      id,
      name: 'Big',
      cards: [
        for (var i = 0; i < 1000; i++)
          track(
            'c$i',
            artists: [CardRef(id: 'a$i', name: 'Artist $i')],
          ),
      ],
    );
    expect(log.most, lessThanOrEqualTo(999));
    expect(log.detailWrites, hasLength(3));
    expect(log.detailWrites.reduce((a, b) => a + b), 2000);
  });

  for (final insertOnly in [true, false]) {
    test(
      'plugin restores orphan edits on first write (insert only $insertOnly)',
      () async {
        final card = track(
          'again',
          artist: 'Ed Sheeran',
          artists: [eds],
          album: divide,
        );
        await writer.upsertCards(id, [card]);
        final old = await db.select(db.tracks).getSingle();
        await upsertTrackEdit(
          db,
          trackUid: old.uid,
          edits: TrackEdits({
            TrackEditField.title: 'Saved',
            TrackEditField.description: 'Description',
          }),
          sourceKind: TrackEditSourceKind.plugin,
          now: 1,
        );
        expect(
          await collectOrphanTracks(
            db,
            now: DateTime.now().millisecondsSinceEpoch,
          ),
          1,
        );
        if (insertOnly) {
          await writer.insertMissingCards(id, [card]);
        } else {
          await writer.upsertCards(id, [card]);
        }
        final row = await db.select(db.tracks).getSingle();
        expect((row.uid, row.title), (old.uid, 'Saved'));
        expect(
          decodeExtraTags(await blobOf('again')).description,
          'Description',
        );
        expect((await refsOf('again')).album?.id, divide.id);
      },
    );
  }

  test('the scanner never writes the blob of an online row', () async {
    await writer.upsertCards(id, [
      track('t1', artist: 'A', artists: [eds], album: divide),
    ]);
    final before = await blobOf('t1');
    final onlineSource = (await db.select(db.sources).getSingle()).id;
    final folder = await addScanFolder(db);
    PendingSnapshotWrite snap() => PendingSnapshotWrite(
      PendingTrackSnapshot.local(
        folder: folder,
        file: listed('t1'),
        read: tagged('A'),
        now: scanNow,
      ),
    );
    // Aimed at the online source: not a live mount, so nothing is written.
    final out = await writeBatch(db, onlineSource, [snap()]);
    expect(out.sourceGone, isTrue);
    expect(await blobOf('t1'), before);
    // The same locator under a folder source is another row.
    await writeBatch(db, folder.sourceId, [snap()]);
    expect(await blobOf('t1'), before);
    expect(await db.select(db.tracks).get(), hasLength(2));
  });
}
