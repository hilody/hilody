import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart';
import 'package:hilody/src/library/data/scan/track_gc_runner.dart';

import '../library/ui/membership/membership_invariant.dart';
import 'support/test_db.dart';

const _day = 24 * 60 * 60 * 1000;
const _now = 100 * _day;

void main() {
  late AppDatabase db;
  late int local;
  late int plugin;

  setUp(() async {
    db = openTestDb();
    local = await addSource(db, name: 'local');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'plugin');
  });
  tearDown(() => db.close());

  Future<Set<int>> remaining() async => {
    for (final t in await db.select(db.tracks).get()) t.id,
  };

  Future<int> cloudMissing({required bool folder}) async {
    final cloud = await addSource(db, kind: 'x-gone', name: 'cloud');
    await addMount(db, cloud, root: '/cloud');
    if (folder) await addRemoteLibraryFolder(db, cloud, 'in', 'in', 1);
    return addAgedTrack(db, cloud, 'in/a', TrackStatus.missing);
  }

  test('inside the grace period', () async {
    final ids = [
      await addAgedTrack(
        db,
        local,
        'm',
        TrackStatus.missing,
        at: _now - missingGraceMs + 1,
      ),
      await addAgedTrack(
        db,
        local,
        'h',
        TrackStatus.hidden,
        at: _now - hiddenGraceMs + 1,
      ),
      await addAgedTrack(
        db,
        plugin,
        'r',
        TrackStatus.remote,
        at: _now - remoteGraceMs + 1,
      ),
    ];
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), ids.toSet());
  });

  test(
    'a missing song of a cloud source never scanned since is kept',
    () async {
      final id = await cloudMissing(folder: true);
      expect(await collectOrphanTracks(db, now: _now), 0);
      // A scan that finished when the song went missing confirms nothing.
      await db.customStatement('UPDATE source_mounts SET last_scan_at = 1000');
      expect(await collectOrphanTracks(db, now: _now), 0);
      expect(await remaining(), {id});
    },
  );

  test('present rows, however old', () async {
    await addAgedTrack(db, local, 'p', TrackStatus.present);
    expect(await collectOrphanTracks(db, now: _now), 0);
  });

  test('hidden in a live source with a disabled mount', () async {
    await addMount(db, local, root: '/m');
    final id = await addAgedTrack(db, local, 'h', TrackStatus.present);
    await setMountEnabled(db, local, false, 1000);
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {id});
  });

  test('the lyrics choice row of a live track stays', () async {
    final id = await addAgedTrack(db, local, 'p', TrackStatus.present);
    await db.customStatement(
      "INSERT INTO track_lyrics_choices (track_id, mode, updated_at) VALUES (?, 'off', 1)",
      [id],
    );
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {id});
    final rows = await db
        .customSelect('SELECT 1 FROM track_lyrics_choices')
        .get();
    expect(rows, hasLength(1));
  });

  test('the translation language of a live track stays', () async {
    final id = await addAgedTrack(db, local, 'tp', TrackStatus.present);
    await db.customStatement(
      "INSERT INTO track_translation_prefs (track_id, target_lang, updated_at) VALUES (?, 'vi', 1)",
      [id],
    );
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(
      await db.customSelect('SELECT 1 FROM track_translation_prefs').get(),
      hasLength(1),
    );
  });

  test('a song with its own speed is kept until the speed goes', () async {
    final remote = await addAgedTrack(db, plugin, 'r', TrackStatus.remote);
    final missing = await addAgedTrack(db, local, 'm', TrackStatus.missing);
    for (final id in [remote, missing]) {
      await db.customStatement(
        'INSERT INTO song_speeds (track_id, speed_pct, updated_at) VALUES (?, 125, 1)',
        [id],
      );
    }
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {remote, missing});
    await db.customStatement('DELETE FROM song_speeds');
    expect(await collectOrphanTracks(db, now: _now), 2);
    expect(await remaining(), isEmpty);
  });

  test('the kept lyrics and rejects of a live track stay', () async {
    final id = await addAgedTrack(db, local, 'q', TrackStatus.present);
    await db.customStatement(
      'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
      "remote_id, plain_text, pinned_at, updated_at) VALUES (?, 'pin:a', 'p', 'P', 'r', 'w', 1, 1)",
      [id],
    );
    await db.customStatement(
      'INSERT INTO lyrics_rejects (track_id, provider_id, remote_id, rejected_at) '
      "VALUES (?, 'p', 'r', 1)",
      [id],
    );
    expect(await collectOrphanTracks(db, now: _now), 0);
    for (final t in ['lyrics_pins', 'lyrics_rejects']) {
      expect(await db.customSelect('SELECT 1 FROM $t').get(), hasLength(1));
    }
  });

  test(
    'a missing track past grace is collected despite its kept lyrics',
    () async {
      final id = await addAgedTrack(db, local, 'g', TrackStatus.missing);
      await db.customStatement(
        'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
        "remote_id, plain_text, pinned_at, updated_at) VALUES (?, 'pin:b', 'p', 'P', 'r', 'w', 1, 1)",
        [id],
      );
      expect(await collectOrphanTracks(db, now: _now), 1);
      expect(await remaining(), isEmpty);
      expect(await db.customSelect('SELECT 1 FROM lyrics_pins').get(), isEmpty);
    },
  );

  test('referenced by a playlist, even past grace', () async {
    final pl = await addPlaylist(db);
    final r = await addAgedTrack(db, plugin, 'r', TrackStatus.remote);
    final m = await addAgedTrack(db, local, 'm', TrackStatus.missing);
    await addEntry(db, pl, r, sortKey: 'a');
    await addEntry(db, pl, m, sortKey: 'b');
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {r, m});
  });

  test('referenced only by a tombstoned play', () async {
    final id = await addAgedTrack(db, local, 'm', TrackStatus.missing);
    await addPlay(db, id, playedAt: 5, deletedAt: 6);
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {id});
  });

  test('rated or with a lyrics offset', () async {
    final rated = await addAgedTrack(
      db,
      local,
      'm',
      TrackStatus.missing,
      rating: 4,
    );
    final offset = await addAgedTrack(db, local, 'o', TrackStatus.missing);
    await db.customStatement(
      'UPDATE tracks SET lyrics_offset_ms = 250 WHERE id = ?',
      [offset],
    );
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {rated, offset});
  });

  test('referenced by a table created at run time', () async {
    await db.customStatement(
      'CREATE TABLE pro_like_refs (id INTEGER PRIMARY KEY, '
      'track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE RESTRICT)',
    );
    final kept = await addAgedTrack(db, local, 'k', TrackStatus.missing);
    await addAgedTrack(db, local, 'g', TrackStatus.missing);
    await db.customStatement(
      'INSERT INTO pro_like_refs (track_id) VALUES (?)',
      [kept],
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {kept});
  });

  test('a temp table of the same name does not hide a reference', () async {
    final pl = await addPlaylist(db);
    final id = await addAgedTrack(db, local, 'm', TrackStatus.missing);
    await addEntry(db, pl, id, sortKey: 'a');
    await db.customStatement(
      'CREATE TEMP TABLE playlist_entries (track_id INTEGER)',
    );
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {id});
  });

  test(
    'an online song in the Library is kept past grace, one outside is not',
    () async {
      final inLibrary = await addAgedTrack(
        db,
        plugin,
        'in',
        TrackStatus.remote,
      );
      final outside = await addAgedTrack(db, plugin, 'out', TrackStatus.remote);
      await db.customStatement(
        'UPDATE tracks SET in_library = 1 WHERE id = ?',
        [inLibrary],
      );
      expect(await collectOrphanTracks(db, now: _now), 1);
      expect(await remaining(), {inLibrary});
      expect(await remaining(), isNot(contains(outside)));
    },
  );

  test('an excluded file is kept while present or hidden', () async {
    final present = await addAgedTrack(db, local, 'p', TrackStatus.present);
    final hidden = await addAgedTrack(db, local, 'h', TrackStatus.hidden);
    final plainHidden = await addAgedTrack(db, local, 'x', TrackStatus.hidden);
    await db.customStatement(
      'UPDATE tracks SET excluded_at = 5 WHERE id IN (?, ?)',
      [present, hidden],
    );
    // The row that is not excluded is collected, so the survival of the
    // excluded one comes from the guard and not from the grace period.
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {present, hidden});
    expect(await remaining(), isNot(contains(plainHidden)));
  });

  test('an excluded file that went missing is collected after grace', () async {
    final missing = await addAgedTrack(db, local, 'm', TrackStatus.missing);
    final young = await addAgedTrack(
      db,
      local,
      'y',
      TrackStatus.missing,
      at: _now - missingGraceMs + 1,
    );
    await db.customStatement(
      'UPDATE tracks SET excluded_at = 5 WHERE id IN (?, ?)',
      [missing, young],
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {young});
  });

  test('a remote row is collected whatever flags it carries, unless in the Library', () async {
    final stray = await addAgedTrack(db, plugin, 'a', TrackStatus.remote);
    final kept = await addAgedTrack(db, plugin, 'b', TrackStatus.remote);
    await db.customStatement(
      'UPDATE tracks SET excluded_at = 5 WHERE id IN (?, ?)',
      [stray, kept],
    );
    await db.customStatement('UPDATE tracks SET in_library = 1 WHERE id = ?', [
      kept,
    ]);
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {kept});
  });

  test('a remote song held by saved_item_tracks is kept past grace until the item is deleted', () async {
    // Deliberately inconsistent FK fixture: inserts a live saved_item_tracks
    // row for an in_library = 0 remote track directly to pin RESTRICT GC
    // protection independently of Library membership.
    final held = await addAgedTrack(db, plugin, 'held', TrackStatus.remote);
    final itemId = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: 'saved:gc-1',
            kind: SavedItemKind.album,
            sourceId: plugin,
            remoteId: 'alb-gc-1',
            snapshotJson: '{}',
            savedAt: 1000,
            updatedAt: 1000,
          ),
        );
    await db
        .into(db.savedItemTracks)
        .insert(
          SavedItemTracksCompanion.insert(
            savedItemId: itemId,
            trackId: held,
            position: 0,
            addedAt: 1000,
          ),
        );
    expect(await collectOrphanTracks(db, now: _now), 0);
    expect(await remaining(), {held});

    await (db.delete(db.savedItems)..where((s) => s.id.equals(itemId))).go();
    await expectSavedItemInvariant(db);
    expect(await collectOrphanTracks(db, now: _now), 1);
    await expectSavedItemInvariant(db);
    expect(await remaining(), isEmpty);
  });

  test('runTrackGc purges expired tombstoned saved items and collects their remote songs', () async {
    final oldHeld = await addAgedTrack(db, plugin, 'old', TrackStatus.remote);
    final freshHeld = await addAgedTrack(
      db,
      plugin,
      'fresh',
      TrackStatus.remote,
    );
    final liveTombRow = await addAgedTrack(
      db,
      plugin,
      'tomb-row',
      TrackStatus.remote,
    );

    final expiredItem = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: 'saved:expired',
            kind: SavedItemKind.album,
            sourceId: plugin,
            remoteId: 'alb-expired',
            snapshotJson: '{}',
            savedAt: 1000,
            updatedAt: 1000,
            deletedAt: Value(_now - removedEntryGraceMs),
          ),
        );
    final freshItem = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: 'saved:fresh',
            kind: SavedItemKind.album,
            sourceId: plugin,
            remoteId: 'alb-fresh',
            snapshotJson: '{}',
            savedAt: 1000,
            updatedAt: 1000,
            deletedAt: Value(_now - removedEntryGraceMs + 1),
          ),
        );
    final liveItem = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: 'saved:live',
            kind: SavedItemKind.album,
            sourceId: plugin,
            remoteId: 'alb-live',
            snapshotJson: '{}',
            savedAt: 1000,
            updatedAt: 1000,
          ),
        );
    await db
        .into(db.savedItemTracks)
        .insert(
          SavedItemTracksCompanion.insert(
            savedItemId: expiredItem,
            trackId: oldHeld,
            position: 0,
            addedAt: 1000,
          ),
        );
    await db
        .into(db.savedItemTracks)
        .insert(
          SavedItemTracksCompanion.insert(
            savedItemId: freshItem,
            trackId: freshHeld,
            position: 0,
            addedAt: 1000,
          ),
        );
    await db
        .into(db.savedItemTracks)
        .insert(
          SavedItemTracksCompanion.insert(
            savedItemId: liveItem,
            trackId: liveTombRow,
            position: 0,
            addedAt: 1000,
            deletedAt: Value(_now - removedEntryGraceMs - 1000),
          ),
        );

    await expectSavedItemInvariant(db);
    expect(await runTrackGc(db, now: _now), 1);
    await expectSavedItemInvariant(db);
    expect(await remaining(), {freshHeld, liveTombRow});
    final items = await db.select(db.savedItems).get();
    expect(
      items.map((i) => i.uid),
      unorderedEquals(['saved:fresh', 'saved:live']),
    );
    final liveRows = await (db.select(
      db.savedItemTracks,
    )..where((r) => r.savedItemId.equals(liveItem))).get();
    expect(liveRows, hasLength(1));
    expect(liveRows.single.deletedAt, isNotNull);
  });

  test('the row of a version the user chose is kept', () async {
    final chosen = await addAgedTrack(db, plugin, 'c', TrackStatus.remote);
    final found = await addAgedTrack(db, plugin, 'f', TrackStatus.remote);
    for (final (item, id, flag) in [('a', chosen, 1), ('b', found, 0)]) {
      await db.customStatement(
        'INSERT INTO play_matches (from_install, item_id, track_uid, chosen, '
        "updated_at) SELECT 'zing', '$item', uid, $flag, 1 FROM tracks "
        'WHERE id = $id',
      );
    }
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {chosen});

    // Forgotten: collected as any other.
    await db.customStatement('DELETE FROM play_matches');
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), isEmpty);
  });
}
