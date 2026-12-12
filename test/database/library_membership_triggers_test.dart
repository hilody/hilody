import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/playlist_entry_sql.dart';
import 'package:kanaru/src/library/data/playlists/favorite_entries.dart';
import 'package:kanaru/src/library/data/playlists/playlist_import_writes.dart';
import 'package:kanaru/src/library/data/playlists/playlist_sql.dart'
    show writablePlaylistPredicate;
import 'package:kanaru/src/library/domain/playlists/playlist_import.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'support/test_db.dart';

/// An online song enters the Library when it joins a playlist of the user or
/// Favorites. Saved queues, mood playlists and deleted playlists never add.
void main() {
  late AppDatabase db;
  late int local;
  late int plugin;
  late int remote;
  late int localTrack;

  setUp(() async {
    db = openTestDb();
    local = await addSource(db, name: 'local');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'plugin');
    remote = await addTrack(
      db,
      plugin,
      locator: 'r1',
      status: TrackStatus.remote,
    );
    localTrack = await addTrack(db, local, locator: 'l1.flac');
  });
  tearDown(() => db.close());

  Future<Track> track(int id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id))).getSingle();

  Future<void> expectAdded(int id, {required int addedAt}) async {
    final t = await track(id);
    expect(t.inLibrary, 1);
    expect(t.addedAt, addedAt);
    expect(t.lib, 1);
  }

  Future<void> expectUntouched(int id) async {
    final t = await track(id);
    expect(t.inLibrary, 0);
    expect(t.addedAt, 1000);
    expect(t.lib, 0);
  }

  Future<int> normalPlaylist() => addPlaylist(db);

  test('both triggers carry the writable-playlist rule of the app', () async {
    // `playlist_sql.dart` states the rule on unqualified columns, SQLite
    // keeps the trigger text with its own spacing (and drift drops the alias
    // qualifier): compare without whitespace and without `p.`.
    String squash(String s) => s.replaceAll(RegExp(r'\s+|\bp\.'), '');
    for (final name in [
      'playlist_entries_library_insert',
      'playlist_entries_library_revive',
    ]) {
      final sql = squash(
        (await db
                .customSelect(
                  'SELECT sql FROM sqlite_master WHERE name = ?',
                  variables: [Variable.withString(name)],
                )
                .getSingle())
            .read<String>('sql'),
      );
      // The whole guard, start to end: an extra term or a shortened rule fails.
      expect(
        sql,
        contains(
          'EXISTS(SELECT1FROMplaylistsASpWHEREid=new.playlist_idAND'
          '${squash(writablePlaylistPredicate)})'
          'ANDNOTEXISTS(SELECT1FROMtracksASvWHEREv.idBETWEENnew.track_idANDnew.track_idANDv.lib=1)'
          'BEGIN',
        ),
        reason: name,
      );
    }
  });

  group('entries that put a song in the Library', () {
    test('a user playlist add', () async {
      final pl = await normalPlaylist();
      await addEntry(db, pl, remote, sortKey: 'a', now: 4242);
      await expectAdded(remote, addedAt: 4242);
    });

    test('an imported playlist keeps its kind null and adds too', () async {
      final pl = await addPlaylist(db, kind: null, name: 'Imported');
      await addEntry(db, pl, remote, sortKey: 'a', now: 3000);
      await expectAdded(remote, addedAt: 3000);
    });

    test('Favorites add (the writer of the heart)', () async {
      final result = await appendFavoriteEntries(db, [remote], 5000);
      expect(result.added, [remote]);
      await expectAdded(remote, addedAt: 5000);
    });

    test('an M3U import', () async {
      await createImportedPlaylistWrite(
        db,
        name: 'Mix',
        entries: [ImportedTrack(TrackId(remote))],
        now: 6000,
      );
      await expectAdded(remote, addedAt: 6000);
    });

    test('a revived entry counts like a new one', () async {
      final pl = await normalPlaylist();
      final entry = await addEntry(db, pl, remote, sortKey: 'a', now: 2000);
      await db.customStatement(
        'UPDATE playlist_entries SET deleted_at = 2500 WHERE id = ?',
        [entry],
      );
      // The song left the Library by hand (the removal of an online song from the Library, which no writer does yet).
      await db.customStatement(
        'UPDATE tracks SET in_library = 0, added_at = 1000 WHERE id = ?',
        [remote],
      );
      expect((await track(remote)).lib, 0);
      await db.customStatement(
        'UPDATE playlist_entries SET deleted_at = NULL, added_at = 7000 '
        'WHERE id = ?',
        [entry],
      );
      await expectAdded(remote, addedAt: 7000);
    });

    test('a favorite revived through the upsert', () async {
      await appendFavoriteEntries(db, [remote], 2000);
      await db.customStatement('UPDATE playlist_entries SET deleted_at = 2500');
      await db.customStatement(
        'UPDATE tracks SET in_library = 0, added_at = 1000 WHERE id = ?',
        [remote],
      );
      await appendFavoriteEntries(db, [remote], 8000);
      await expectAdded(remote, addedAt: 8000);
    });

    test(
      'an entry already in the Library keeps the date of the song',
      () async {
        final first = await normalPlaylist();
        final second = await normalPlaylist();
        await addEntry(db, first, remote, sortKey: 'a', now: 2000);
        await addEntry(db, second, remote, sortKey: 'a', now: 9000);
        await expectAdded(remote, addedAt: 2000);
      },
    );

    test('a local row is not touched', () async {
      final pl = await normalPlaylist();
      await addEntry(db, pl, localTrack, sortKey: 'a', now: 4242);
      final t = await track(localTrack);
      expect(t.inLibrary, 0);
      expect(t.addedAt, 1000);
      expect(t.lib, 1);
    });

    test('a watcher of tracks re-emits after the insert', () async {
      final seen = <int>[];
      final sub = (db.select(db.tracks)..where((t) => t.id.equals(remote)))
          .watchSingle()
          .listen((t) => seen.add(t.lib));
      await pumpEventQueue();
      await db.transaction(
        () async => appendEntries(db, await normalPlaylist(), [remote], 1000),
      );
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, [0, 1]);
    });
  });

  group('entries that do not', () {
    test('a saved queue', () async {
      final other = await addTrack(
        db,
        plugin,
        locator: 'r2',
        status: TrackStatus.remote,
      );
      final outcome = await recordSavedQueue(
        db,
        trackIds: [remote, other],
        now: 5000,
      );
      expect(outcome, SavedQueueOutcome.saved);
      final entries = await db.select(db.playlistEntries).get();
      expect(entries, hasLength(2), reason: 'the queue must have been written');
      await expectUntouched(remote);
      await expectUntouched(other);
    });

    test('a mood playlist', () async {
      final mood = await addPlaylist(db, kind: PlaylistKind.mood, nameKey: 'm');
      await addEntry(db, mood, remote, sortKey: 'a');
      await expectUntouched(remote);
    });

    test('a deleted playlist', () async {
      final pl = await normalPlaylist();
      await db.customStatement(
        'UPDATE playlists SET deleted_at = 2000 WHERE id = ?',
        [pl],
      );
      await addEntry(db, pl, remote, sortKey: 'a');
      await expectUntouched(remote);
    });

    test('reviving an entry of a deleted playlist', () async {
      final pl = await normalPlaylist();
      final entry = await addEntry(db, pl, remote, sortKey: 'a');
      await db.customStatement(
        'UPDATE playlist_entries SET deleted_at = 2000 WHERE id = ?',
        [entry],
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 0, added_at = 1000 WHERE id = ?',
        [remote],
      );
      await db.customStatement(
        'UPDATE playlists SET deleted_at = 2100 WHERE id = ?',
        [pl],
      );
      await db.customStatement(
        'UPDATE playlist_entries SET deleted_at = NULL WHERE id = ?',
        [entry],
      );
      await expectUntouched(remote);
    });

    test('an entry that is born deleted', () async {
      final pl = await normalPlaylist();
      await db
          .into(db.playlistEntries)
          .insert(
            PlaylistEntriesCompanion.insert(
              uid: 'dead',
              playlistId: pl,
              trackId: remote,
              sortKey: 'a',
              addedAt: 3000,
              updatedAt: 3000,
              deletedAt: const Value(3000),
            ),
          );
      await expectUntouched(remote);
    });

    test('a write to an entry that does not revive it', () async {
      final pl = await normalPlaylist();
      final entry = await addEntry(db, pl, remote, sortKey: 'a');
      await db.customStatement(
        'UPDATE tracks SET in_library = 0, added_at = 1000 WHERE id = ?',
        [remote],
      );
      await db.customStatement(
        "UPDATE playlist_entries SET sort_key = 'b', deleted_at = NULL "
        'WHERE id = ?',
        [entry],
      );
      await expectUntouched(remote);
    });
  });
}
