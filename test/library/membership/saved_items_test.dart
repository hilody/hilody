import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/library/data/browse/album_artist_queries.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/home/home_reads.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart';
import 'package:hilody/src/library/data/scan/track_gc_runner.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../ui/membership/membership_invariant.dart';

const _sourceUid = 'src:plugin-1';
const _snap = SavedItemSnapshot(
  title: 'Midnights',
  artistLine: 'Taylor Swift',
  year: 2022,
  trackCount: 2,
  capped: false,
);

void main() {
  late AppDatabase db;
  late SavedItemStore store;
  late MembershipRepository membership;
  late int sourceId;

  setUp(() async {
    db = openTestDb();
    store = SavedItemStore(db);
    membership = MembershipRepository(db);
    sourceId = await addSource(
      db,
      kind: SourceKind.plugin,
      uid: _sourceUid,
      name: 'Stream',
      root: 'inst-1',
    );
  });
  tearDown(() => db.close());

  Future<TrackId> addRemoteTrack(
    String locator, {
    String title = 'Song',
    String? album,
    String? albumArtistKey,
    String? albumTitleKey,
    int now = 100,
  }) async {
    final id = await db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            uid: trackUid(_sourceUid, locator),
            sourceId: sourceId,
            locator: locator,
            relPath: locator,
            title: title,
            album: Value(album),
            albumArtistKey: Value(albumArtistKey),
            albumTitleKey: Value(albumTitleKey),
            status: const Value(TrackStatus.remote),
            addedAt: now,
            updatedAt: now,
          ),
        );
    return TrackId(id);
  }

  Future<Track> readTrack(TrackId id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id.value))).getSingle();

  Future<SavedItem> itemOf(SavedRef ref) {
    final uid = savedItemUid(ref.sourceUid, ref.kind, ref.remoteId);
    return (db.select(
      db.savedItems,
    )..where((s) => s.uid.equals(uid))).getSingle();
  }

  Future<List<SavedItemTrack>> rowsOf(SavedRef ref) async {
    final item = await itemOf(ref);
    return (db.select(db.savedItemTracks)
          ..where((r) => r.savedItemId.equals(item.id))
          ..orderBy([(r) => OrderingTerm.asc(r.position)]))
        .get();
  }

  Future<SavedItemSave> save(
    SavedRef ref,
    List<TrackId> ids, {
    SavedItemSnapshot snapshot = _snap,
    bool complete = true,
    bool capped = false,
    int now = 1000,
  }) async {
    final result = await db.transaction(
      () => saveItemWrite(
        db,
        sourceId: sourceId,
        sourceUid: ref.sourceUid,
        kind: ref.kind,
        remoteId: ref.remoteId,
        snapshot: snapshot,
        ids: ids,
        complete: complete,
        capped: capped,
        now: now,
        createIfMissing: true,
      ),
    );
    await expectSavedItemInvariant(db);
    return result!;
  }

  Future<SavedItemSave?> refresh(
    SavedRef ref,
    List<TrackId> ids, {
    SavedItemSnapshot snapshot = _snap,
    bool complete = true,
    bool capped = false,
    int now = 2000,
  }) async {
    final result = await db.transaction(
      () => saveItemWrite(
        db,
        sourceId: sourceId,
        sourceUid: ref.sourceUid,
        kind: ref.kind,
        remoteId: ref.remoteId,
        snapshot: snapshot,
        ids: ids,
        complete: complete,
        capped: capped,
        now: now,
        createIfMissing: false,
      ),
    );
    await expectSavedItemInvariant(db);
    return result;
  }

  Future<Unsave?> unsave(SavedRef ref, int now) async {
    final receipt = await store.unsave(ref, now);
    await expectSavedItemInvariant(db);
    return receipt;
  }

  Future<void> undoUnsave(Unsave receipt, int now) async {
    await store.undoUnsave(receipt, now);
    await expectSavedItemInvariant(db);
  }

  Future<void> commitUnsave(Unsave receipt) async {
    await store.commitUnsave(receipt);
    await expectSavedItemInvariant(db);
  }

  Future<int?> runGc(int now) async {
    final count = await runTrackGc(db, now: now);
    await expectSavedItemInvariant(db);
    return count;
  }

  // Deliberately inconsistent fixture setup: drops a track out of the Library
  // while a live saved item still holds it, used only to verify unsave skips
  // already-out tracks from oldAddedAt.
  Future<void> seedInconsistentOutOfLibrary(TrackId id) => db.customStatement(
    'UPDATE tracks SET in_library = 0 WHERE id = ?',
    [id.value],
  );

  test(
    'SavedItemSnapshot json round-trip and equality, and Unsave equality',
    () {
      final decoded = SavedItemSnapshot.fromJson(_snap.toJson());
      expect(decoded, _snap);
      expect(decoded.hashCode, _snap.hashCode);
      expect(_snap.toJson().containsKey('url'), isFalse);

      const noYear = SavedItemSnapshot(
        title: 'Mix',
        artistLine: '',
        trackCount: 10,
        capped: true,
      );
      expect(noYear.toJson().containsKey('year'), isFalse);
      expect(SavedItemSnapshot.fromJson(noYear.toJson()), noYear);

      final u1 = Unsave(
        itemId: 5,
        kind: SavedItemKind.album,
        deletedAt: 123,
        actionId: 'act-1',
        oldAddedAt: {const TrackId(1): 10, const TrackId(2): 20},
      );
      final u2 = Unsave(
        itemId: 5,
        kind: SavedItemKind.album,
        deletedAt: 123,
        actionId: 'act-1',
        oldAddedAt: {const TrackId(2): 20, const TrackId(1): 10},
      );
      final u3 = Unsave(
        itemId: 5,
        kind: SavedItemKind.album,
        deletedAt: 124,
        actionId: 'act-1',
        oldAddedAt: {const TrackId(1): 10, const TrackId(2): 20},
      );
      final u4 = Unsave(
        itemId: 5,
        kind: SavedItemKind.album,
        deletedAt: 123,
        actionId: 'act-2',
        oldAddedAt: {const TrackId(1): 10, const TrackId(2): 20},
      );
      final u5 = Unsave(
        itemId: 5,
        kind: SavedItemKind.playlistRemote,
        deletedAt: 123,
        actionId: 'act-1',
        oldAddedAt: {const TrackId(1): 10, const TrackId(2): 20},
      );
      expect(u1, u2);
      expect(u1.hashCode, u2.hashCode);
      expect(u1, isNot(u3));
      expect(u1, isNot(u4));
      expect(u1, isNot(u5));
    },
  );

  test(
    'save puts remote songs into Songs, Albums, and Recently Added',
    () async {
      final t1 = await addRemoteTrack(
        'r1',
        title: 'Lavender Haze',
        album: 'Midnights',
        albumArtistKey: 'taylor swift',
        albumTitleKey: 'midnights',
      );
      final t2 = await addRemoteTrack(
        'r2',
        title: 'Maroon',
        album: 'Midnights',
        albumArtistKey: 'taylor swift',
        albumTitleKey: 'midnights',
      );
      const ref = (
        sourceUid: _sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-1',
      );

      expect(
        await songIds(
          db,
          const AllSongs(),
          SortOrder.by(SortCriterion.title),
          '',
        ),
        isEmpty,
      );
      expect(await albumSummaries(db), isEmpty);
      expect(await readAddedIds(db, limit: 20), isEmpty);

      final saved = await save(ref, [t1, t2], now: 5000);
      expect(saved, (added: 2, already: 0, capped: false));

      expect(
        await songIds(
          db,
          const AllSongs(),
          SortOrder.by(SortCriterion.title),
          '',
        ),
        unorderedEquals([t1, t2]),
      );
      expect((await albumSummaries(db)).single.title, 'Midnights');
      expect(await readAddedIds(db, limit: 20), unorderedEquals([t1, t2]));
      expect((await readTrack(t1)).addedAt, 5000);
      expect(
        await store.savedRemoteIds(_sourceUid, SavedItemKind.album, [
          'alb-1',
          'alb-2',
        ]),
        {'alb-1'},
      );
    },
  );

  test('kept captures pre-existing, shared-item, inherited, and duplicate-in-list cases', () async {
    final preExisting = await addRemoteTrack('pre');
    final shared = await addRemoteTrack('shared');
    final dupInList = await addRemoteTrack('dup');
    await membership.addRemote([preExisting], 500);

    const refA = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-a',
    );
    const refB = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.playlistRemote,
      remoteId: 'pl-b',
    );

    final resA = await save(refA, [
      preExisting,
      shared,
      dupInList,
      dupInList,
    ], now: 1000);
    expect(resA, (added: 2, already: 1, capped: false));

    final rowsA = {for (final r in await rowsOf(refA)) TrackId(r.trackId): r};
    expect(rowsA[preExisting]!.kept, 1);
    expect(rowsA[shared]!.kept, 0);
    expect(rowsA[dupInList]!.kept, 0);

    // Save B containing preExisting (inherits kept = 1 from A) and shared
    // (held by A with kept = 0, so B gets kept = 0).
    final resB = await save(refB, [preExisting, shared], now: 2000);
    expect(resB, (added: 0, already: 2, capped: false));

    final rowsB = {for (final r in await rowsOf(refB)) TrackId(r.trackId): r};
    expect(rowsB[preExisting]!.kept, 1);
    expect(rowsB[shared]!.kept, 0);
  });

  test('unsaveImpact and unsave remove only unheld, unkept songs', () async {
    final plain = await addRemoteTrack('plain');
    final fav = await addRemoteTrack('fav');
    final inPlaylist = await addRemoteTrack('pl');
    final inOtherSaved = await addRemoteTrack('other');
    final keptSong = await addRemoteTrack('kept');
    final inQueue = await addRemoteTrack('queue');
    final inMood = await addRemoteTrack('mood');
    final alreadyOut = await addRemoteTrack('out');

    await membership.addRemote([keptSong], 400);

    const refA = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-main',
    );
    const refB = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-other',
    );

    await save(refA, [
      plain,
      fav,
      inPlaylist,
      inOtherSaved,
      keptSong,
      inQueue,
      inMood,
      alreadyOut,
    ], now: 1000);
    await save(refB, [inOtherSaved], now: 1100);

    // Add holders: Favorites, writable user playlist.
    await FavoritesRepository(db, now: () => 1200).setFavorite([fav], true);
    final userPl = await addPlaylist(db, name: 'Mix');
    await addEntry(db, userPl, inPlaylist.value, sortKey: 'a0', now: 1200);

    // Add non-holders: saved queue and mood playlist.
    final queuePl = await addPlaylist(
      db,
      name: 'Saved Queue',
      kind: PlaylistKind.queue,
    );
    await addEntry(db, queuePl, inQueue.value, sortKey: 'a0', now: 1200);
    final moodPl = await addPlaylist(
      db,
      name: 'Chill',
      kind: PlaylistKind.mood,
      nameKey: 'chill',
    );
    await addEntry(db, moodPl, inMood.value, sortKey: 'a0', now: 1200);

    // Deliberately inconsistent fixture: alreadyOut is already out of Library.
    await seedInconsistentOutOfLibrary(alreadyOut);

    // Candidates expected: plain, inQueue, inMood (3 leaving out of 7 live in Library).
    expect(await store.unsaveImpact(refA), (leaving: 3, total: 7));

    final receipt = await unsave(refA, 3000);
    expect(receipt, isNotNull);
    expect(receipt!.deletedAt, 3000);
    expect(receipt.oldAddedAt, {plain: 1000, inQueue: 1000, inMood: 1000});
    expect(receipt.oldAddedAt.containsKey(alreadyOut), isFalse);

    for (final gone in [plain, inQueue, inMood, alreadyOut]) {
      expect((await readTrack(gone)).inLibrary, 0, reason: '$gone');
    }
    for (final stayed in [fav, inPlaylist, inOtherSaved, keptSong]) {
      expect((await readTrack(stayed)).inLibrary, 1, reason: '$stayed');
    }

    // Second un-save returns null.
    expect(await unsave(refA, 3500), isNull);
    expect(await store.unsaveImpact(refA), (leaving: 0, total: 0));
  });

  test(
    'undo restores flags and added_at; stale undo and stale commit are no-ops',
    () async {
      final t1 = await addRemoteTrack('t1');
      final t2 = await addRemoteTrack('t2');
      const ref = (
        sourceUid: _sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-undo',
      );

      await save(ref, [t1, t2], now: 1000);
      expect((await itemOf(ref)).savedAt, 1000);
      final firstReceipt = await unsave(ref, 2000);
      expect((await readTrack(t1)).inLibrary, 0);

      await undoUnsave(firstReceipt!, 2500);
      expect((await readTrack(t1)).inLibrary, 1);
      expect((await readTrack(t1)).addedAt, 1000);
      expect((await itemOf(ref)).savedAt, 1000);
      expect(
        (jsonDecode((await itemOf(ref)).snapshotJson) as Map<String, Object?>)
            .containsKey('_unsave'),
        isFalse,
      );
      expect(await isSavedQuery(db, ref), isTrue);

      // Un-save again, then re-save inside undo window, then apply stale undo & stale commit.
      final secondReceipt = await unsave(ref, 3000);
      expect((await readTrack(t1)).inLibrary, 0);

      final resaved = await save(ref, [t1, t2], now: 4000);
      expect(resaved, (added: 2, already: 0, capped: false));
      expect((await readTrack(t1)).inLibrary, 1);
      expect((await readTrack(t1)).addedAt, 4000);
      expect((await itemOf(ref)).savedAt, 4000);
      expect((await itemOf(ref)).deletedAt, isNull);

      // Stale commit must not delete the revived item.
      await commitUnsave(secondReceipt!);
      expect(await isSavedQuery(db, ref), isTrue);
      expect(
        await songIds(
          db,
          const AllSongs(),
          SortOrder.by(SortCriterion.title),
          '',
        ),
        unorderedEquals([t1, t2]),
      );

      // Stale undo must not overwrite added_at or saved_at.
      await undoUnsave(secondReceipt, 4500);
      expect((await readTrack(t1)).addedAt, 4000);
      expect((await itemOf(ref)).savedAt, 4000);

      // Real commit deletes the tombstoned item and cascades rows.
      final thirdReceipt = await unsave(ref, 5000);
      await commitUnsave(thirdReceipt!);
      expect(await db.select(db.savedItems).get(), isEmpty);
      expect(await db.select(db.savedItemTracks).get(), isEmpty);
    },
  );

  for (final sameClock in [false, true]) {
    test('stale receipt after un-save, undo, un-save again is a no-op and second receipt still undoes '
        '(${sameClock ? 'equal' : 'different'} timestamp)', () async {
      final t1 = await addRemoteTrack('t1');
      final t2 = await addRemoteTrack('t2');
      const ref = (
        sourceUid: _sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-receipt-id',
      );

      await save(ref, [t1, t2], now: 1000);
      final r1 = (await unsave(ref, 2000))!;
      await undoUnsave(r1, 2000);
      final secondStamp = sameClock ? 2000 : 3000;
      final r2 = (await unsave(ref, secondStamp))!;
      expect(r1.actionId, isNot(r2.actionId));
      expect((await readTrack(t1)).inLibrary, 0);
      expect((await readTrack(t2)).inLibrary, 0);

      // Stale undo with r1 must not revive r2's tombstone.
      await undoUnsave(r1, 4000);
      expect((await itemOf(ref)).deletedAt, secondStamp);
      expect(await isSavedQuery(db, ref), isFalse);
      expect((await readTrack(t1)).inLibrary, 0);
      expect((await readTrack(t2)).inLibrary, 0);

      // Stale commit with r1 must not delete r2's tombstone.
      await commitUnsave(r1);
      expect((await itemOf(ref)).deletedAt, secondStamp);

      // Second receipt still undoes cleanly.
      await undoUnsave(r2, 4500);
      expect(await isSavedQuery(db, ref), isTrue);
      expect((await readTrack(t1)).inLibrary, 1);
      expect((await readTrack(t1)).addedAt, 1000);
      expect((await readTrack(t2)).inLibrary, 1);
      expect((await readTrack(t2)).addedAt, 1000);
    });
  }

  test('undoing an item after the only other holder was unsaved still restores the shared song', () async {
    final shared = await addRemoteTrack('shared');
    const refA = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'a',
    );
    const refB = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'b',
    );
    await save(refA, [shared], now: 1000);
    await save(refB, [shared], now: 1100);

    final rA = await unsave(refA, 2000);
    expect(rA!.oldAddedAt, isEmpty);
    await unsave(refB, 2100);
    expect((await readTrack(shared)).inLibrary, 0);

    await undoUnsave(rA, 2200);
    expect((await readTrack(shared)).inLibrary, 1);
  });

  test('item with every row tombstoned reads not saved and re-save brings all songs back', () async {
    final t1 = await addRemoteTrack('t1');
    final t2 = await addRemoteTrack('t2');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-all-tomb',
    );

    await save(ref, [t1, t2], now: 1000);
    await db.customStatement('UPDATE saved_item_tracks SET deleted_at = 2000');
    await db.customStatement(
      'UPDATE tracks SET in_library = 0 WHERE id IN (?, ?)',
      [t1.value, t2.value],
    );
    await expectSavedItemInvariant(db);

    expect(await isSavedQuery(db, ref), isFalse);
    expect(
      await store.savedRemoteIds(_sourceUid, SavedItemKind.album, [
        'alb-all-tomb',
      ]),
      isEmpty,
    );

    final freshSnap = const SavedItemSnapshot(
      title: 'Midnights (Updated)',
      artistLine: 'Taylor Swift',
      year: 2022,
      trackCount: 2,
      capped: false,
    );
    final resaved = await save(ref, [t1, t2], snapshot: freshSnap, now: 3000);
    expect(resaved, (added: 2, already: 0, capped: false));
    expect(await isSavedQuery(db, ref), isTrue);
    expect((await readTrack(t1)).inLibrary, 1);
    expect((await readTrack(t2)).inLibrary, 1);
    final rows = await rowsOf(ref);
    expect(rows.every((r) => r.deletedAt == null), isTrue);
    final item = await db.select(db.savedItems).getSingle();
    expect(item.savedAt, 3000);
    expect(item.snapshotJson, contains('Midnights (Updated)'));
  });

  test('refresh adds new, skips tombstoned, updates positions, drops only when complete and uncapped, and pins dropped song in other item', () async {
    final t1 = await addRemoteTrack('t1');
    final t2 = await addRemoteTrack('t2');
    final t3 = await addRemoteTrack('t3');
    final t4 = await addRemoteTrack('t4');
    const refA = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.playlistRemote,
      remoteId: 'pl-1',
    );
    const refB = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.playlistRemote,
      remoteId: 'pl-2',
    );

    // Partial refresh preserves saved trackCount and capped flags until a
    // complete or capped refresh runs, while updating title/artist metadata.
    const bigCappedSnap = SavedItemSnapshot(
      title: 'Old Title',
      artistLine: 'Old Curator',
      year: 2021,
      trackCount: 1000,
      capped: true,
    );
    await save(refA, [t1, t2, t3], snapshot: bigCappedSnap, now: 1000);
    await save(refB, [t3], now: 1100);
    expect((await rowsOf(refB)).single.kept, 0);

    // Tombstone t2 in refA (simulating single-song removal).
    await db.customStatement(
      'UPDATE saved_item_tracks SET deleted_at = 1500 WHERE track_id = ?',
      [t2.value],
    );
    await db.customStatement('UPDATE tracks SET in_library = 0 WHERE id = ?', [
      t2.value,
    ]);
    await expectSavedItemInvariant(db);

    // Partial refresh (complete: false): adds t4, skips tombstoned t2, does NOT drop t3,
    // and keeps the previously saved trackCount (1000) and capped (true).
    final partial = await refresh(
      refA,
      [t4, t2, t1],
      snapshot: const SavedItemSnapshot(
        title: 'Renamed Mix',
        artistLine: 'New Curator',
        year: 2024,
        trackCount: 3,
        capped: false,
      ),
      complete: false,
      now: 2000,
    );
    expect(partial, (added: 1, already: 2, capped: false));
    final partialSnap = SavedItemSnapshot.fromJson(
      jsonDecode((await itemOf(refA)).snapshotJson) as Map<String, Object?>,
    );
    expect(partialSnap.title, 'Renamed Mix');
    expect(partialSnap.artistLine, 'New Curator');
    expect(partialSnap.year, 2024);
    expect(partialSnap.trackCount, 1000);
    expect(partialSnap.capped, isTrue);
    expect((await readTrack(t4)).inLibrary, 1);
    expect((await readTrack(t2)).inLibrary, 0);
    final afterPartial = {
      for (final r in await rowsOf(refA)) TrackId(r.trackId): r,
    };
    expect(afterPartial.keys, unorderedEquals([t1, t2, t3, t4]));
    expect(afterPartial[t4]!.position, 0);
    expect(afterPartial[t1]!.position, 2);
    expect(afterPartial[t2]!.deletedAt, 1500);

    // Capped refresh with complete: true and default snapshot (capped: false)
    // normalizes both persisted snapshot and return value to capped: true and
    // forces complete = false -> t3 still not dropped.
    final cappedRes = await refresh(
      refA,
      [t1, t4],
      complete: true,
      capped: true,
      now: 2500,
    );
    expect(cappedRes, (added: 0, already: 2, capped: true));
    expect((await rowsOf(refA)).map((r) => TrackId(r.trackId)), contains(t3));
    expect(
      SavedItemSnapshot.fromJson(
        jsonDecode((await itemOf(refA)).snapshotJson) as Map<String, Object?>,
      ).capped,
      isTrue,
    );

    // Reverse mismatch (snapshot.capped: true, capped param: false, complete: true)
    // also normalizes to capped: true so snapshot, return value, and drop suppression agree.
    const cappedSnap = SavedItemSnapshot(
      title: 'Midnights',
      artistLine: 'Taylor Swift',
      year: 2022,
      trackCount: 2,
      capped: true,
    );
    final reverseCappedRes = await refresh(
      refA,
      [t1, t4],
      snapshot: cappedSnap,
      complete: true,
      capped: false,
      now: 2600,
    );
    expect(reverseCappedRes, (added: 0, already: 2, capped: true));
    expect((await rowsOf(refA)).map((r) => TrackId(r.trackId)), contains(t3));
    expect(
      SavedItemSnapshot.fromJson(
        jsonDecode((await itemOf(refA)).snapshotJson) as Map<String, Object?>,
      ).capped,
      isTrue,
    );

    // Complete uncapped refresh drops t3: t3 stays in Library AND gets pinned in refB.
    final completeRes = await refresh(
      refA,
      [t4, t1],
      complete: true,
      capped: false,
      now: 3000,
    );
    expect(completeRes, (added: 0, already: 2, capped: false));
    expect(
      SavedItemSnapshot.fromJson(
        jsonDecode((await itemOf(refA)).snapshotJson) as Map<String, Object?>,
      ).capped,
      isFalse,
    );
    final afterComplete = {
      for (final r in await rowsOf(refA)) TrackId(r.trackId): r,
    };
    expect(afterComplete.keys, unorderedEquals([t1, t2, t4]));
    expect(afterComplete[t2]!.deletedAt, 1500);
    expect((await readTrack(t3)).inLibrary, 1);
    expect((await rowsOf(refB)).single.kept, 1);

    // Un-saving refB now keeps t3 because it was pinned!
    expect(await store.unsaveImpact(refB), (leaving: 0, total: 1));
    await unsave(refB, 3500);
    expect((await readTrack(t3)).inLibrary, 1);

    // saved_at of refA was preserved across refreshes.
    final itemA = await (db.select(
      db.savedItems,
    )..where((s) => s.remoteId.equals('pl-1'))).getSingle();
    expect(itemA.savedAt, 1000);
    expect(itemA.updatedAt, 3000);
  });

  test('refresh after un-save and empty refresh are no-ops; invalid inputs throw ArgumentError', () async {
    final t1 = await addRemoteTrack('t1');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-noop',
    );

    // Refresh while never saved -> null.
    expect(await refresh(ref, [t1], now: 1000), isNull);
    expect((await readTrack(t1)).inLibrary, 0);

    // Empty refresh on saved item -> null, rows unchanged.
    await save(ref, [t1], now: 1100);
    expect(await refresh(ref, const [], now: 1200), isNull);
    expect(await rowsOf(ref), hasLength(1));

    // Refresh after un-save -> null, track stays out of Library.
    await unsave(ref, 1500);
    expect(await refresh(ref, [t1], now: 1600), isNull);
    expect((await readTrack(t1)).inLibrary, 0);

    // Empty save throws ArgumentError.
    await expectLater(save(ref, const []), throwsArgumentError);
    await expectSavedItemInvariant(db);
  });

  test('unsupported kinds are rejected before lookup or mutation across every public entry', () async {
    final t1 = await addRemoteTrack('t1');
    const artistRef = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.artist,
      remoteId: 'art-1',
    );
    const unknownRef = (sourceUid: _sourceUid, kind: 'unknown', remoteId: 'x');
    // Seed an existing live artist row whose uid matches artistRef, plus a
    // tombstoned artist row to verify undo/commit cannot touch artist rows.
    final liveArtistId = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: savedItemUid(
              artistRef.sourceUid,
              artistRef.kind,
              artistRef.remoteId,
            ),
            kind: SavedItemKind.artist,
            sourceId: sourceId,
            remoteId: artistRef.remoteId,
            snapshotJson: '{}',
            savedAt: 1000,
            updatedAt: 1000,
          ),
        );
    final tombArtistId = await db
        .into(db.savedItems)
        .insert(
          SavedItemsCompanion.insert(
            uid: savedItemUid(_sourceUid, SavedItemKind.artist, 'art-tomb'),
            kind: SavedItemKind.artist,
            sourceId: sourceId,
            remoteId: 'art-tomb',
            snapshotJson: '{"_unsave":"act-art"}',
            savedAt: 1000,
            updatedAt: 2000,
            deletedAt: const Value(2000),
          ),
        );

    final artistReceipt = Unsave(
      itemId: tombArtistId,
      kind: SavedItemKind.artist,
      deletedAt: 2000,
      actionId: 'act-art',
      oldAddedAt: const {},
    );
    for (final badRef in [artistRef, unknownRef]) {
      await expectLater(save(badRef, [t1]), throwsArgumentError);
      await expectLater(refresh(badRef, [t1]), throwsArgumentError);
      await expectLater(store.unsave(badRef, 2000), throwsArgumentError);
      await expectLater(store.unsaveImpact(badRef), throwsArgumentError);
      await expectLater(
        store.savedRemoteIds(badRef.sourceUid, badRef.kind, [badRef.remoteId]),
        throwsArgumentError,
      );
      await expectLater(
        store.savedRemoteIds(badRef.sourceUid, badRef.kind, const []),
        throwsArgumentError,
      );
      await expectLater(isSavedQuery(db, badRef), throwsArgumentError);
      expect(() => store.watchSaved(badRef), throwsArgumentError);
      expect(() => watchSavedQuery(db, badRef), throwsArgumentError);
    }
    await expectLater(
      store.undoUnsave(artistReceipt, 2500),
      throwsArgumentError,
    );
    await expectLater(store.commitUnsave(artistReceipt), throwsArgumentError);

    // Even a receipt claiming kind=album but targeting the artist row's id
    // must not modify the artist row.
    final mismatchedReceipt = Unsave(
      itemId: tombArtistId,
      kind: SavedItemKind.album,
      deletedAt: 2000,
      actionId: 'act-art',
      oldAddedAt: const {},
    );
    await undoUnsave(mismatchedReceipt, 2500);
    await commitUnsave(mismatchedReceipt);

    // Both existing artist rows are completely untouched.
    final liveRow = await (db.select(
      db.savedItems,
    )..where((s) => s.id.equals(liveArtistId))).getSingle();
    expect(liveRow.deletedAt, isNull);
    final tombRow = await (db.select(
      db.savedItems,
    )..where((s) => s.id.equals(tombArtistId))).getSingle();
    expect(tombRow.deletedAt, 2000);
  });

  test('un-save and reads still work when the source is tombstoned', () async {
    final t1 = await addRemoteTrack('t1');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'alb-removed-src',
    );
    await save(ref, [t1], now: 1000);

    await db.customStatement(
      'UPDATE sources SET deleted_at = 2000 WHERE id = ?',
      [sourceId],
    );

    expect(
      await store.savedRemoteIds(_sourceUid, SavedItemKind.album, [
        'alb-removed-src',
      ]),
      {'alb-removed-src'},
    );
    expect(await store.watchSaved(ref).first, isTrue);
    expect(await store.unsaveImpact(ref), (leaving: 1, total: 1));

    final receipt = await unsave(ref, 3000);
    expect(receipt, isNotNull);
    expect((await readTrack(t1)).inLibrary, 0);
  });

  test(
    'watchSaved emits updates on save, un-save, undo, and full row tombstone',
    () async {
      final t1 = await addRemoteTrack('t1');
      const ref = (
        sourceUid: _sourceUid,
        kind: SavedItemKind.album,
        remoteId: 'alb-watch',
      );

      final states = <bool>[];
      final sub = store.watchSaved(ref).listen(states.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(Duration.zero);

      await save(ref, [t1], now: 1000);
      await Future<void>.delayed(Duration.zero);

      final receipt = await unsave(ref, 2000);
      await Future<void>.delayed(Duration.zero);

      await undoUnsave(receipt!, 2500);
      await Future<void>.delayed(Duration.zero);

      await commitUnsave(receipt);
      await Future<void>.delayed(Duration.zero);

      await db.customUpdate(
        'UPDATE saved_item_tracks SET deleted_at = 3000',
        updates: {db.savedItemTracks},
        updateKind: UpdateKind.update,
      );
      await expectSavedItemInvariant(db);
      await Future<void>.delayed(Duration.zero);

      expect(states, [false, true, false, true, false]);
    },
  );

  test('purge removes old unsaved tombstones so GC collects their tracks while keeping live-item row tombstones', () async {
    const day = 24 * 60 * 60 * 1000;
    const now = 100 * day;
    final tGone = await addRemoteTrack('gone', now: 1000);
    final tLiveTomb = await addRemoteTrack('live-tomb', now: 1000);
    const refOld = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'old',
    );
    const refLive = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'live',
    );

    await save(refOld, [tGone], now: 1000);
    await save(refLive, [tLiveTomb], now: 1000);
    await unsave(refOld, now - removedEntryGraceMs);
    await db.customStatement(
      'UPDATE saved_item_tracks SET deleted_at = ? WHERE track_id = ?',
      [now - removedEntryGraceMs - 1000, tLiveTomb.value],
    );
    await db.customStatement(
      'UPDATE tracks SET in_library = 0, updated_at = 1000 WHERE id IN (?, ?)',
      [tGone.value, tLiveTomb.value],
    );
    await expectSavedItemInvariant(db);

    expect(await runGc(now), 1);
    final remainingIds = (await db.select(db.tracks).get())
        .map((t) => TrackId(t.id))
        .toSet();
    expect(remainingIds, {tLiveTomb});
    expect(await rowsOf(refLive), hasLength(1));
  });

  test('single removal then un-save excludes the removed song and undo un-save keeps it tombstoned', () async {
    final t1 = await addRemoteTrack('cross-1');
    final t2 = await addRemoteTrack('cross-2');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'cross-a',
    );
    await save(ref, [t1, t2], now: 1000);

    // Single removal removes t1 and tombstones its saved_item_tracks row.
    await membership.removeRemote([t1], 2000);
    await expectSavedItemInvariant(db);
    expect((await readTrack(t1)).inLibrary, 0);
    expect((await readTrack(t2)).inLibrary, 1);
    expect(await store.unsaveImpact(ref), (leaving: 1, total: 1));

    // Un-save removes only t2; t1 is not in oldAddedAt.
    final unsaveReceipt = await unsave(ref, 3000);
    expect(unsaveReceipt, isNotNull);
    expect(unsaveReceipt!.oldAddedAt.keys, [t2]);
    expect((await readTrack(t2)).inLibrary, 0);

    // Undo un-save revives only t2; t1 remains tombstoned and out of Library.
    await undoUnsave(unsaveReceipt, 4000);
    expect((await readTrack(t1)).inLibrary, 0);
    expect((await readTrack(t2)).inLibrary, 1);
    final rows = await rowsOf(ref);
    expect(rows.firstWhere((r) => r.trackId == t1.value).deletedAt, 2000);
    expect(rows.firstWhere((r) => r.trackId == t2.value).deletedAt, isNull);
  });

  test('un-save then single removal of a held song tombstones the row on the tombstoned item too', () async {
    final tShared = await addRemoteTrack('shared');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'cross-b',
    );
    await save(ref, [tShared], now: 1000);
    await FavoritesRepository(db, now: () => 1500).setFavorite([tShared], true);

    // Un-save tombstones the item, but tShared stays in Library via Favorite.
    final unsaveReceipt = await unsave(ref, 2000);
    expect(unsaveReceipt, isNotNull);
    expect(unsaveReceipt!.oldAddedAt, isEmpty);
    expect((await readTrack(tShared)).inLibrary, 1);

    // Single removal drops Favorite, leaves Library, and tombstones the row
    // on the tombstoned saved item too.
    await membership.removeRemote([tShared], 3000);
    await expectSavedItemInvariant(db);
    expect((await readTrack(tShared)).inLibrary, 0);

    // Undo un-save must NOT resurrect tShared into the Library.
    await undoUnsave(unsaveReceipt, 4000);
    expect((await readTrack(tShared)).inLibrary, 0);
    expect((await rowsOf(ref)).single.deletedAt, 3000);
  });

  test('explicit addRemote on a song held by a saved item pins it against later un-save', () async {
    final t1 = await addRemoteTrack('pin-1');
    final t2 = await addRemoteTrack('pin-2');
    const ref = (
      sourceUid: _sourceUid,
      kind: SavedItemKind.album,
      remoteId: 'cross-pin',
    );
    await save(ref, [t1, t2], now: 1000);
    expect(await store.unsaveImpact(ref), (leaving: 2, total: 2));

    // Explicit add pins t1 even though it is already in Library.
    expect(await membership.addRemote([t1], 2000), (
      added: 0,
      already: 1,
      notRemote: 0,
    ));
    expect(await store.unsaveImpact(ref), (leaving: 1, total: 2));

    final receipt = await unsave(ref, 3000);
    expect(receipt!.oldAddedAt.keys, [t2]);
    expect((await readTrack(t1)).inLibrary, 1);
    expect((await readTrack(t2)).inLibrary, 0);
  });
}
