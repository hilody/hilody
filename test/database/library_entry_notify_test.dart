import 'package:drift/drift.dart'
    show
        OrderingTerm,
        TableUpdate,
        TableUpdateQuery,
        UpdateKind,
        WritePropagation;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/playlist_entry_sql.dart';
import 'package:kanaru/src/library/data/playlists/favorite_entries.dart';
import 'package:kanaru/src/library/data/playlists/playlist_copy_writes.dart';
import 'package:kanaru/src/library/data/playlists/playlist_entry_writes.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';

import 'support/test_db.dart';

/// A write to `playlist_entries` wakes the `tracks` readers only when an
/// online song may have entered the Library.
void main() {
  late AppDatabase db;
  late int local;
  late int remote;
  late int other;
  late int playlist;
  var tracksEvents = 0;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db, name: 'local');
    final plugin = await addSource(db, kind: SourceKind.plugin, name: 'p');
    local = await addTrack(db, src, locator: 'a.flac');
    remote = await addTrack(
      db,
      plugin,
      locator: 'r1',
      status: TrackStatus.remote,
    );
    other = await addTrack(
      db,
      plugin,
      locator: 'r2',
      status: TrackStatus.remote,
    );
    playlist = await addPlaylist(db);
    tracksEvents = 0;
    final sub = db
        .tableUpdates(TableUpdateQuery.onTableName('tracks'))
        .listen((_) => tracksEvents++);
    addTearDown(sub.cancel);
    await pumpEventQueue();
  });
  tearDown(() => db.close());

  Future<int> events(Future<void> Function() write) async {
    final before = tracksEvents;
    await write();
    await pumpEventQueue();
    return tracksEvents - before;
  }

  test('the generated rules had the entry rules, the override has none', () {
    bool entryToTracks(Object rule) =>
        rule is WritePropagation &&
        rule.result.isNotEmpty &&
        rule.result.every((u) => u.table == 'tracks') &&
        [
          const TableUpdate('playlist_entries', kind: UpdateKind.insert),
          const TableUpdate('playlist_entries', kind: UpdateKind.update),
        ].any(rule.on.matches);
    // The generated list comes from the base class (`$AppDatabase`).
    final generated = db.generatedStreamUpdateRules.rules;
    expect(generated.where(entryToTracks), hasLength(2));
    expect(db.streamUpdateRules.rules.where(entryToTracks), isEmpty);
    expect(
      db.streamUpdateRules.rules.length,
      generated.length - 2,
      reason: 'nothing else is dropped',
    );
  });

  test('a heart of a local song wakes no tracks reader', () async {
    expect(await events(() => appendFavoriteEntries(db, [local], 5000)), 0);
  });

  test('a reorder, a removal and a local add wake none', () async {
    final first = await addEntry(db, playlist, local, sortKey: 'a0');
    await addEntry(db, playlist, local, sortKey: 'a1');
    final rows =
        await (db.select(db.playlistEntries)
              ..where((e) => e.playlistId.equals(playlist))
              ..orderBy([(e) => OrderingTerm(expression: e.sortKey)]))
            .get();
    final playlistUid = (await (db.select(
      db.playlists,
    )..where((p) => p.id.equals(playlist))).getSingle()).uid;
    expect(
      await events(
        () => db.transaction(() => appendEntries(db, playlist, [local], 5000)),
      ),
      0,
      reason: 'a local add',
    );
    expect(
      await events(
        () => moveEntryWrite(db, playlistUid, rows.last.uid, null, 6000),
      ),
      0,
      reason: 'a reorder',
    );
    expect(first, isNonZero);
    expect(
      await events(
        () => removeEntriesWrite(db, playlistUid, [rows.first.uid], 7000),
      ),
      0,
      reason: 'a removal',
    );
  });

  test('a saved queue of online songs wakes none', () async {
    late SavedQueueOutcome outcome;
    expect(
      await events(() async {
        outcome = await recordSavedQueue(
          db,
          trackIds: [remote, other],
          now: 5000,
        );
      }),
      0,
    );
    expect(outcome, SavedQueueOutcome.saved);
    expect(
      await events(
        () => recordSavedQueue(db, trackIds: [other, remote], now: 6000),
      ),
      0,
    );
  });

  test('an online heart wakes tracks readers once', () async {
    expect(await events(() => appendFavoriteEntries(db, [remote], 5000)), 1);
  });

  test('an online add to a playlist wakes them once', () async {
    expect(
      await events(
        () => db.transaction(
          () => appendEntries(db, playlist, [remote, other, remote], 5000),
        ),
      ),
      1,
    );
  });

  test('undoing a removal of an online song wakes them once', () async {
    final entry = await addEntry(db, playlist, remote, sortKey: 'a');
    final uid = (await (db.select(
      db.playlistEntries,
    )..where((e) => e.id.equals(entry))).getSingle()).uid;
    final playlistUid = (await (db.select(
      db.playlists,
    )..where((p) => p.id.equals(playlist))).getSingle()).uid;
    await db.customStatement(
      'UPDATE playlist_entries SET deleted_at = 2000 WHERE id = ?',
      [entry],
    );
    final removal = PlaylistRemoval(
      playlistUid: playlistUid,
      entryUids: [uid],
      removedAt: 2000,
    );
    expect(await events(() => undoRemovalWrite(db, removal, 3000)), 1);
  });

  test('an add to a mood playlist wakes none', () async {
    final mood = await addPlaylist(db, kind: PlaylistKind.mood, nameKey: 'm');
    expect(
      await events(
        () => db.transaction(() => appendEntries(db, mood, [remote], 5000)),
      ),
      0,
    );
  });

  test(
    'copying a playlist of online songs puts them in the Library once',
    () async {
      final mood = await addPlaylist(db);
      await addEntry(db, mood, remote, sortKey: 'a');
      // The song left the Library again (a removal no writer does yet).
      await db.customStatement(
        'UPDATE tracks SET in_library = 0 WHERE id = ?',
        [remote],
      );
      final moodUid = (await (db.select(
        db.playlists,
      )..where((p) => p.id.equals(mood))).getSingle()).uid;
      expect(
        (await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(remote))).getSingle()).lib,
        0,
      );
      late String? copy;
      final n = await events(
        () => db.transaction(() async {
          copy = await duplicatePlaylistWrite(
            db,
            moodUid,
            name: 'Copy',
            copyCover: false,
            now: 9000,
          );
        }),
      );
      expect(copy, isNotNull);
      expect(n, 1);
      final t = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(remote))).getSingle();
      expect(t.inLibrary, 1);
      expect(t.lib, 1);
    },
  );
}
