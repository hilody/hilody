import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../ui/membership/membership_invariant.dart';

void main() {
  late AppDatabase db;
  late MembershipRepository repo;
  late SavedItemStore savedStore;
  late int source;
  late TrackId local, remote;
  setUp(() async {
    db = openTestDb();
    repo = MembershipRepository(db);
    savedStore = SavedItemStore(db);
    source = await addSource(db, uid: 'src:1');
    local = TrackId(await addTrack(db, source, locator: 'file'));
    remote = TrackId(
      await addTrack(db, source, locator: 'cloud', status: TrackStatus.remote),
    );
  });
  tearDown(() => db.close());
  Future<Track> read(TrackId id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id.value))).getSingle();

  const snap = SavedItemSnapshot(
    title: 'After Hours',
    artistLine: 'The Weeknd',
    year: 2020,
    trackCount: 2,
    capped: false,
  );

  Future<SavedItem> saveAlbum(
    String remoteId,
    List<TrackId> ids, {
    int now = 1000,
    bool createIfMissing = true,
  }) async {
    await db.transaction(
      () => saveItemWrite(
        db,
        sourceId: source,
        sourceUid: 'src:1',
        kind: SavedItemKind.album,
        remoteId: remoteId,
        snapshot: snap,
        ids: ids,
        complete: true,
        capped: false,
        now: now,
        createIfMissing: createIfMissing,
      ),
    );
    final uid = savedItemUid('src:1', SavedItemKind.album, remoteId);
    return (db.select(
      db.savedItems,
    )..where((s) => s.uid.equals(uid))).getSingle();
  }

  test(
    'add, exclude and restore notify tracks without playlist updates',
    () async {
      final changes = <String>[];
      final sub = db.tableUpdates().listen((updates) {
        changes.addAll(updates.map((update) => update.table));
      });
      addTearDown(sub.cancel);
      await repo.addRemote([remote], 10);
      await repo.exclude([local], 20);
      await repo.restore([local]);
      await Future<void>.delayed(Duration.zero);
      expect(changes.where((name) => name == 'tracks'), hasLength(3));
      expect(changes, isNot(contains('playlist_entries')));
      expect(changes, isNot(contains('playlists')));
    },
  );

  test(
    'counts distinct ids across a large selection and preserves first add',
    () async {
      expect(await repo.addRemote([], 10), (
        added: 0,
        already: 0,
        notRemote: 0,
      ));
      expect(
        await repo.addRemote([
          remote,
          remote,
          local,
          ...List.generate(1200, (i) => TrackId(100 + i)),
        ], 20),
        (added: 1, already: 0, notRemote: 1201),
      );
      expect(await repo.addRemote([remote], 30), (
        added: 0,
        already: 1,
        notRemote: 0,
      ));
      expect((await read(remote)).addedAt, 20);
      expect((await read(remote)).lib, 1);
      expect((await read(local)).inLibrary, 0);
      expect(await collectOrphanTracks(db, now: remoteGraceMs + 2000), 0);
    },
  );

  test(
    'only changed local ids are undoable and a later exclusion survives',
    () async {
      final first = await repo.exclude([local, remote, TrackId(-1)], 20);
      expect(first, Exclusion([local], 20));
      expect(() => first.ids.clear(), throwsUnsupportedError);
      expect((await repo.exclude([local], 30)).ids, isEmpty);
      expect((await read(local)).excludedAt, 20);
      expect((await read(remote)).excludedAt, isNull);
      expect(await repo.restore([local]), 1);
      await repo.exclude([local], 40);
      await repo.undoExclusion(first);
      expect((await read(local)).excludedAt, 40);
      expect(await repo.restoreAll(), 1);
      expect((await read(local)).lib, 1);
    },
  );

  test('mixed removal and undo leave local playlist entries live', () async {
    final p = await addPlaylist(db);
    await addEntry(db, p, local.value, sortKey: 'a0');
    await addEntry(db, p, remote.value, sortKey: 'a1');
    final receipt = await repo.excludeOrRemove([remote, local], 2000);
    expect(receipt.local.ids, {local});
    expect(receipt.remote.oldAddedAt, {remote: 1000});
    expect((await read(local)).lib, 0);
    expect((await read(remote)).lib, 0);
    final live = db.select(db.playlistEntries)
      ..where((e) => e.deletedAt.isNull());
    expect((await live.getSingle()).trackId, local.value);
    await repo.undoExcludeOrRemove(receipt, 3000);
    expect((await read(local)).lib, 1);
    expect((await read(remote)).lib, 1);
    expect(await live.get(), hasLength(2));
  });

  test(
    'a failing transaction rolls back exclusions, membership and tombstones',
    () async {
      await addEntry(db, await addPlaylist(db), remote.value, sortKey: 'a0');
      await expectLater(
        db.transaction(() async {
          await repo.excludeOrRemove([local, remote], 2000);
          expect(
            (await db.select(db.playlistEntries).getSingle()).deletedAt,
            2000,
          );
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect((await read(local)).excludedAt, isNull);
      expect((await read(remote)).inLibrary, 1);
      expect(
        (await db.select(db.playlistEntries).getSingle()).deletedAt,
        isNull,
      );
    },
  );

  test('removeRemoteConfirmed rejects unconfirmed favorite or playlist growth without writing', () async {
    await repo.addRemote([remote], 1000);
    final confirmed = await repo.impactOf([remote]);
    expect(confirmed.favoriteRemote, isEmpty);

    // Favorite added after impactOf: must write nothing and return fresh impact.
    await FavoritesRepository(db, now: () => 1500).setFavorite([remote], true);
    final favChanged = await repo.removeRemoteConfirmed(
      [remote],
      2000,
      confirmed: confirmed,
    );
    expect(favChanged, isA<RemovalImpactChanged<RemoteRemoval>>());
    final freshFav = (favChanged as RemovalImpactChanged<RemoteRemoval>).impact;
    expect(freshFav.favoriteRemote, {remote});
    expect((await read(remote)).inLibrary, 1);

    // Playlist added after freshFav: still rejected without writing.
    final pl = await addPlaylist(db, uid: 'pl-new', name: 'New');
    await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-new');
    final plChanged = await repo.removeRemoteConfirmed(
      [remote],
      2500,
      confirmed: freshFav,
    );
    expect(plChanged, isA<RemovalImpactChanged<RemoteRemoval>>());
    final freshPl = (plChanged as RemovalImpactChanged<RemoteRemoval>).impact;
    expect(freshPl.playlistsByTrack[remote]?.map((p) => p.uid), ['pl-new']);
    expect((await read(remote)).inLibrary, 1);

    // Shrinking loss (unfavoriting) is allowed when confirmed with favorite.
    await FavoritesRepository(db, now: () => 2600).setFavorite([remote], false);
    final applied = await repo.removeRemoteConfirmed(
      [remote],
      3000,
      confirmed: freshPl,
    );
    expect(applied, isA<RemovalApplied<RemoteRemoval>>());
    expect((await read(remote)).inLibrary, 0);
  });

  test('excludeOrRemoveConfirmed writes neither local nor remote when remote loss grew', () async {
    await repo.addRemote([remote], 1000);
    final confirmed = await repo.impactOf([local, remote]);

    await FavoritesRepository(db, now: () => 1500).setFavorite([remote], true);
    final changed = await repo.excludeOrRemoveConfirmed(
      [local, remote],
      2000,
      confirmed: confirmed,
    );
    expect(changed, isA<RemovalImpactChanged<MembershipRemoval>>());
    expect((await read(local)).excludedAt, isNull);
    expect((await read(remote)).inLibrary, 1);

    final fresh = (changed as RemovalImpactChanged<MembershipRemoval>).impact;
    final applied = await repo.excludeOrRemoveConfirmed(
      [local, remote],
      2500,
      confirmed: fresh,
    );
    expect(applied, isA<RemovalApplied<MembershipRemoval>>());
    expect((await read(local)).excludedAt, 2500);
    expect((await read(remote)).inLibrary, 0);
  });

  test('removeRemoteConfirmed rejects a second copy added to the same playlist without writing', () async {
    final pl = await addPlaylist(db, uid: 'pl-dup', name: 'Chill');
    await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-copy-1');
    final confirmed = await repo.impactOf([remote]);
    expect(confirmed.playlistsByTrack[remote]?.map((p) => p.uid), ['pl-dup']);

    // Second copy added to the SAME playlist after impactOf.
    await addEntry(db, pl, remote.value, sortKey: 'a1', uid: 'e-copy-2');
    final changed = await repo.removeRemoteConfirmed(
      [remote],
      2000,
      confirmed: confirmed,
    );
    expect(changed, isA<RemovalImpactChanged<RemoteRemoval>>());
    expect((await read(remote)).inLibrary, 1);
    final liveBefore = await (db.select(
      db.playlistEntries,
    )..where((e) => e.deletedAt.isNull())).get();
    expect(liveBefore.map((e) => e.uid), ['e-copy-1', 'e-copy-2']);

    // Re-confirming with the fresh impact removes both copies.
    final fresh = (changed as RemovalImpactChanged<RemoteRemoval>).impact;
    final applied = await repo.removeRemoteConfirmed(
      [remote],
      2500,
      confirmed: fresh,
    );
    expect(applied, isA<RemovalApplied<RemoteRemoval>>());
    expect((await read(remote)).inLibrary, 0);
    final liveAfter = await (db.select(
      db.playlistEntries,
    )..where((e) => e.deletedAt.isNull())).get();
    expect(liveAfter, isEmpty);
  });

  test('removeRemote tombstones saved_item_tracks, notifies, revives only matching removedAt, and refresh does not re-add', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-2',
        status: TrackStatus.remote,
      ),
    );
    final item = await saveAlbum('alb-1', [remote, second], now: 1000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    final changes = <String>[];
    final sub = db.tableUpdates().listen((updates) {
      changes.addAll(updates.map((u) => u.table));
    });
    addTearDown(sub.cancel);

    final firstReceipt = await repo.removeRemote([remote], 2000);
    await Future<void>.delayed(Duration.zero);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(changes, contains('saved_item_tracks'));
    expect(firstReceipt.removedAt, 2000);
    expect(firstReceipt.heldRows, [(itemId: item.id, trackId: remote)]);
    expect((await read(remote)).inLibrary, 0);

    // Refresh of the still-saved album must NOT re-add the tombstoned song,
    // and must leave Undo working cleanly.
    await saveAlbum(
      'alb-1',
      [remote, second],
      now: 2500,
      createIfMissing: false,
    );
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 0);

    // Undo revives the row and brings the song back to Library.
    await repo.undoRemoteRemoval(firstReceipt, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    var row =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(row.deletedAt, isNull);

    // A second removal at a newer timestamp supersedes firstReceipt; a stale
    // undo of firstReceipt must keep BOTH membership and tombstone intact.
    final secondReceipt = await repo.removeRemote([remote], 4000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(secondReceipt.removedAt, 4000);
    expect(secondReceipt.removedAt, isNot(firstReceipt.removedAt));

    await repo.undoRemoteRemoval(firstReceipt, 5000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 0);
    row =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(row.deletedAt, 4000);
  });

  for (final sameClock in [false, true]) {
    test(
      'stale removal receipt changes nothing and later receipt still undoes (${sameClock ? 'equal' : 'different'} timestamps)',
      () async {
        final item = await saveAlbum('alb-stale', [remote], now: 1000);
        const ref = (
          sourceUid: 'src:1',
          kind: SavedItemKind.album,
          remoteId: 'alb-stale',
        );
        final pl = await addPlaylist(db, uid: 'pl-stale', name: 'Stale');
        await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-stale');
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);

        final first = await repo.removeRemote([remote], 2000);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect((await read(remote)).inLibrary, 0);

        await repo.undoRemoteRemoval(first, 3000);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect((await read(remote)).inLibrary, 1);
        expect(await isSavedQuery(db, ref), isTrue);

        final secondInput = sameClock ? 2000 : 4000;
        final expectedSecondStamp = sameClock ? 2001 : 4000;
        final second = await repo.removeRemote([remote], secondInput);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(second.removedAt, expectedSecondStamp);
        expect(first.removedAt, isNot(second.removedAt));
        expect(first, isNot(second));
        expect((await read(remote)).inLibrary, 0);
        expect(await isSavedQuery(db, ref), isFalse);

        // Replay stale undo: membership, saved hold, and playlist entry stay removed.
        await repo.undoRemoteRemoval(first, 5000);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect((await read(remote)).inLibrary, 0);
        expect(await isSavedQuery(db, ref), isFalse);
        final holdAfterStaleUndo =
            await (db.select(db.savedItemTracks)..where(
                  (r) =>
                      r.savedItemId.equals(item.id) &
                      r.trackId.equals(remote.value),
                ))
                .getSingle();
        expect(holdAfterStaleUndo.deletedAt, expectedSecondStamp);
        final entryAfterStaleUndo = await db
            .select(db.playlistEntries)
            .getSingle();
        expect(entryAfterStaleUndo.deletedAt, expectedSecondStamp);

        // Replay stale commit: must not delete second's playlist tombstone or consume its pending guard.
        await repo.commitRemoteRemoval(first);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(
          (await db.select(db.playlistEntries).getSingle()).deletedAt,
          expectedSecondStamp,
        );

        // Second receipt still undoes cleanly.
        await repo.undoRemoteRemoval(second, 5500);
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect((await read(remote)).inLibrary, 1);
        expect((await read(remote)).addedAt, 1000);
        expect(await isSavedQuery(db, ref), isTrue);
        final holdAfterUndo =
            await (db.select(db.savedItemTracks)..where(
                  (r) =>
                      r.savedItemId.equals(item.id) &
                      r.trackId.equals(remote.value),
                ))
                .getSingle();
        expect(holdAfterUndo.deletedAt, isNull);
        expect(
          (await db.select(db.playlistEntries).getSingle()).deletedAt,
          isNull,
        );
      },
    );
  }

  test('explicit re-add during undo window preserves kept = 1 when removal undo revives the hold', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-readd-2',
        status: TrackStatus.remote,
      ),
    );
    final item = await saveAlbum('alb-readd', [remote, second], now: 1000);
    const ref = (
      sourceUid: 'src:1',
      kind: SavedItemKind.album,
      remoteId: 'alb-readd',
    );
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    final receipt = await repo.removeRemote([remote], 2000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 0);

    // User explicitly adds `remote` back while the removal SnackBar is open.
    final added = await repo.addRemote([remote], 2500);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(added, (added: 1, already: 0, notRemote: 0));
    expect((await read(remote)).inLibrary, 1);

    // Undo of the removal revives (A, remote) AND pins it (kept = 1).
    await repo.undoRemoteRemoval(receipt, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).addedAt, 2500);
    final revivedRow =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(revivedRow.deletedAt, isNull);
    expect(revivedRow.kept, 1);

    // Un-saving A must keep `remote` in the Library and release `second`.
    await savedStore.unsave(ref, 4000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    expect((await read(second)).inLibrary, 0);
  });

  test('undo scoping: revives only matching (saved_item_id, track_id) pairs even at equal timestamps', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-pair-2',
        status: TrackStatus.remote,
      ),
    );
    final itemA = await saveAlbum('alb-pair-a', [remote, second], now: 1000);
    final itemB = await saveAlbum('alb-pair-b', [remote], now: 1100);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    // Two different tracks removed at the exact same timestamp.
    final r1 = await repo.removeRemote([remote], 2000);
    final r2 = await repo.removeRemote([second], 2000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    // Undoing r1 must revive only `remote`'s holds, leaving (itemA, second) tombstoned.
    await repo.undoRemoteRemoval(r1, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    expect((await read(second)).inLibrary, 0);
    final rowSecond =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(itemA.id) &
                  r.trackId.equals(second.value),
            ))
            .getSingle();
    expect(rowSecond.deletedAt, 2001);
    expect(r2.removedAt, 2001);

    // Direct pair scoping: both (itemA, remote) and (itemB, remote) share the
    // same track_id and deleted_at; reviving only (itemA, remote) must leave
    // (itemB, remote) tombstoned.
    final r3 = await repo.removeRemote([remote], 4000);
    await db.transaction(
      () => reviveSavedItemHoldsWrite(db, [
        (itemId: itemA.id, trackId: remote),
      ], r3.removedAt!),
    );
    final rowA =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(itemA.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    final rowB =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(itemB.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(rowA.deletedAt, isNull);
    expect(rowB.deletedAt, 4000);
  });

  test('revive uses covering index without scanning saved_item_tracks and handles 500 holding items', () async {
    // Verify the SQLite query plan for the exact revive statement uses the
    // index and performs neither a full table scan nor a correlated subquery.
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN $reviveSavedItemHoldsSql',
          variables: [
            Variable.withString('[${remote.value}]'),
            Variable.withInt(2000),
            Variable.withString('[[1,${remote.value}]]'),
          ],
        )
        .get();
    final details = [for (final r in plan) r.read<String>('detail')];
    expect(
      details.any(
        (d) =>
            d.contains('SEARCH saved_item_tracks USING') &&
            d.contains('saved_item_tracks_track'),
      ),
      isTrue,
      reason: 'expected indexed search on saved_item_tracks_track: $details',
    );
    expect(
      details.any((d) => d.contains('SCAN saved_item_tracks')),
      isFalse,
      reason: 'unexpected full table scan: $details',
    );
    expect(
      details.any((d) => d.contains('CORRELATED')),
      isFalse,
      reason: 'unexpected correlated subquery: $details',
    );

    // Functional scale check: one track held by 500 saved items.
    const count = 500;
    await db.transaction(() async {
      for (var i = 0; i < count; i++) {
        await saveItemWrite(
          db,
          sourceId: source,
          sourceUid: 'src:1',
          kind: SavedItemKind.album,
          remoteId: 'alb-many-$i',
          snapshot: snap,
          ids: [remote],
          complete: true,
          capped: false,
          now: 1000,
          createIfMissing: true,
        );
      }
    });
    final receipt = await repo.removeRemote([remote], 2000);
    expect(receipt.heldRows, hasLength(count));
    expect((await read(remote)).inLibrary, 0);

    await repo.undoRemoteRemoval(receipt, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    final liveCount =
        (await db
                .customSelect(
                  'SELECT COUNT(*) AS n FROM saved_item_tracks '
                  'WHERE track_id = ? AND deleted_at IS NULL',
                  variables: [Variable.withInt(remote.value)],
                )
                .getSingle())
            .read<int>('n');
    expect(liveCount, count);
  });

  test('emptying a saved item one song at a time through removeRemote leaves it not saved and re-save restores all songs', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-empty-2',
        status: TrackStatus.remote,
      ),
    );
    const ref = (
      sourceUid: 'src:1',
      kind: SavedItemKind.album,
      remoteId: 'alb-empty',
    );
    await saveAlbum('alb-empty', [remote, second], now: 1000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(await isSavedQuery(db, ref), isTrue);

    final r1 = await repo.removeRemote([remote], 2000);
    await repo.commitRemoteRemoval(r1);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(await isSavedQuery(db, ref), isTrue);

    final r2 = await repo.removeRemote([second], 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(await isSavedQuery(db, ref), isFalse);
    expect(await savedStore.watchSaved(ref).first, isFalse);
    expect(
      await savedStore.savedRemoteIds('src:1', SavedItemKind.album, [
        'alb-empty',
      ]),
      isEmpty,
    );
    await repo.commitRemoteRemoval(r2);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    // Refresh on an emptied (not saved) item is a no-op.
    final refreshResult = await db.transaction(
      () => saveItemWrite(
        db,
        sourceId: source,
        sourceUid: 'src:1',
        kind: SavedItemKind.album,
        remoteId: 'alb-empty',
        snapshot: snap,
        ids: [remote, second],
        complete: true,
        capped: false,
        now: 3500,
        createIfMissing: false,
      ),
    );
    expect(refreshResult, isNull);
    expect((await read(remote)).inLibrary, 0);
    expect((await read(second)).inLibrary, 0);

    // Explicit re-save brings both songs back cleanly.
    await saveAlbum('alb-empty', [remote, second], now: 4000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(await isSavedQuery(db, ref), isTrue);
    expect((await read(remote)).inLibrary, 1);
    expect((await read(second)).inLibrary, 1);
    final rows = await db.select(db.savedItemTracks).get();
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.deletedAt == null), isTrue);
  });

  test('double-undo: removing a track tombstones rows of tombstoned saved items too so undoing un-save keeps it tombstoned', () async {
    final itemA = await saveAlbum('alb-a', [remote], now: 1000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    final itemB = await saveAlbum('alb-b', [remote], now: 1100);
    const refB = (
      sourceUid: 'src:1',
      kind: SavedItemKind.album,
      remoteId: 'alb-b',
    );
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    // Un-save B: B is tombstoned, (B, remote) stays non-tombstoned, remote
    // stays in Library because A holds it.
    final unsaveB = await savedStore.unsave(refB, 2000);
    expect(unsaveB, isNotNull);
    expect(unsaveB!.oldAddedAt, isEmpty);
    expect((await read(remote)).inLibrary, 1);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    // Remove remote: tombstones BOTH (A, remote) and (B, remote).
    final removeReceipt = await repo.removeRemote([remote], 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(removeReceipt.removedAt, 3000);
    expect(removeReceipt.heldRows, [
      (itemId: itemA.id, trackId: remote),
      (itemId: itemB.id, trackId: remote),
    ]);
    expect((await read(remote)).inLibrary, 0);

    // Undo un-save of B: B revives, but (B, remote) must remain tombstoned
    // and remote must remain out of Library.
    await savedStore.undoUnsave(unsaveB, 4000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 0);
    final rowB =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(itemB.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(rowB.deletedAt, 3000);
  });

  test('removeRemoteConfirmed and excludeOrRemoveConfirmed reject unconfirmed saved-item hold without writing', () async {
    await repo.addRemote([remote], 1000);
    final confirmed = await repo.impactOf([local, remote]);
    expect(confirmed.savedHeld, isEmpty);

    await saveAlbum('alb-late', [remote], now: 1500);
    await expectSavedItemInvariant(db);

    final changed = await repo.removeRemoteConfirmed(
      [remote],
      2000,
      confirmed: confirmed,
    );
    expect(changed, isA<RemovalImpactChanged<RemoteRemoval>>());
    final fresh = (changed as RemovalImpactChanged<RemoteRemoval>).impact;
    expect(fresh.savedHeld, {remote});
    expect((await read(remote)).inLibrary, 1);

    final mixedChanged = await repo.excludeOrRemoveConfirmed(
      [local, remote],
      2000,
      confirmed: confirmed,
    );
    expect(mixedChanged, isA<RemovalImpactChanged<MembershipRemoval>>());
    expect((await read(local)).excludedAt, isNull);
    expect((await read(remote)).inLibrary, 1);

    final applied = await repo.removeRemoteConfirmed(
      [remote],
      2500,
      confirmed: fresh,
    );
    expect(applied, isA<RemovalApplied<RemoteRemoval>>());
    expect((await read(remote)).inLibrary, 0);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
  });

  test('removeRemoteConfirmed and excludeOrRemoveConfirmed reject a second saved item holding an already-held song without writing', () async {
    final itemA = await saveAlbum('alb-first', [remote], now: 1000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    final confirmed = await repo.impactOf([local, remote]);
    expect(confirmed.savedHeld, {remote});
    expect(confirmed.savedHeldRows, {(itemId: itemA.id, trackId: remote)});

    // Second saved item B also holds `remote` while the dialog is open.
    final itemB = await saveAlbum('alb-second', [remote], now: 1500);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    final changed = await repo.removeRemoteConfirmed(
      [remote],
      2000,
      confirmed: confirmed,
    );
    expect(changed, isA<RemovalImpactChanged<RemoteRemoval>>());
    final fresh = (changed as RemovalImpactChanged<RemoteRemoval>).impact;
    expect(fresh.savedHeld, {remote});
    expect(fresh.savedHeldRows, {
      (itemId: itemA.id, trackId: remote),
      (itemId: itemB.id, trackId: remote),
    });
    expect((await read(remote)).inLibrary, 1);
    final liveBefore = await (db.select(
      db.savedItemTracks,
    )..where((r) => r.deletedAt.isNull())).get();
    expect(liveBefore, hasLength(2));

    final mixedChanged = await repo.excludeOrRemoveConfirmed(
      [local, remote],
      2000,
      confirmed: confirmed,
    );
    expect(mixedChanged, isA<RemovalImpactChanged<MembershipRemoval>>());
    expect((await read(local)).excludedAt, isNull);
    expect((await read(remote)).inLibrary, 1);

    // Re-confirming with fresh impact tombstones both holds cleanly.
    final applied = await repo.removeRemoteConfirmed(
      [remote],
      2500,
      confirmed: fresh,
    );
    expect(applied, isA<RemovalApplied<RemoteRemoval>>());
    expect((await read(remote)).inLibrary, 0);
    final liveAfter = await (db.select(
      db.savedItemTracks,
    )..where((r) => r.deletedAt.isNull())).get();
    expect(liveAfter, isEmpty);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
  });

  test('explicit addRemote pins saved_item_tracks rows so un-saving keeps the song', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-2',
        status: TrackStatus.remote,
      ),
    );
    final item = await saveAlbum('alb-pin', [remote, second], now: 1000);
    const ref = (
      sourceUid: 'src:1',
      kind: SavedItemKind.album,
      remoteId: 'alb-pin',
    );
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);

    final changes = <String>[];
    final sub = db.tableUpdates().listen((updates) {
      changes.addAll(updates.map((u) => u.table));
    });
    addTearDown(sub.cancel);

    final addResult = await repo.addRemote([remote], 2000);
    await Future<void>.delayed(Duration.zero);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect(addResult, (added: 0, already: 1, notRemote: 0));
    expect(changes, contains('saved_item_tracks'));

    final pinnedRow =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(pinnedRow.kept, 1);

    await savedStore.unsave(ref, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    expect((await read(second)).inLibrary, 0);
  });

  test('removal, undo, and commit write nothing to track_details or saved_items.snapshot_json', () async {
    final withDetails = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-with-details',
        status: TrackStatus.remote,
      ),
    );
    final existingExtra = encodeExtraTags(description: 'original description');
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(withDetails.value),
        extraTags: Value(existingExtra),
      ),
    );
    final item = await saveAlbum('alb-clean', [remote, withDetails], now: 1000);
    final pl = await addPlaylist(db, uid: 'pl-clean', name: 'Clean');
    await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-clean-1');
    await addEntry(db, pl, withDetails.value, sortKey: 'a1', uid: 'e-clean-2');

    final snapshotBefore = item.snapshotJson;
    final detailsBefore = await db.select(db.trackDetails).get();
    expect(detailsBefore.map((d) => d.trackId), [withDetails.value]);

    Future<void> expectUntouchedMetadata() async {
      final detailsNow = await db.select(db.trackDetails).get();
      expect(detailsNow.map((d) => d.trackId), [withDetails.value]);
      expect(detailsNow.single.extraTags, existingExtra);
      final itemNow = await (db.select(
        db.savedItems,
      )..where((s) => s.id.equals(item.id))).getSingle();
      expect(itemNow.snapshotJson, snapshotBefore);
    }

    final r1 = await repo.removeRemote([remote, withDetails], 2000);
    await expectUntouchedMetadata();

    await repo.undoRemoteRemoval(r1, 3000);
    await expectUntouchedMetadata();

    final r2 = await repo.removeRemote([remote, withDetails], 4000);
    await expectUntouchedMetadata();

    await repo.commitRemoteRemoval(r2);
    await expectUntouchedMetadata();
  });

  test('replaying undo after commit is a no-op even though saved hold tombstones stay', () async {
    final item = await saveAlbum('alb-replay', [remote], now: 1000);
    final pl = await addPlaylist(db, uid: 'pl-replay', name: 'Replay');
    await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-replay');

    final receipt = await repo.removeRemote([remote], 2000);
    await repo.commitRemoteRemoval(receipt);
    expect((await read(remote)).inLibrary, 0);
    expect(await db.select(db.playlistEntries).get(), isEmpty);

    await repo.undoRemoteRemoval(receipt, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 0);
    final hold =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(hold.deletedAt, 2000);
  });

  test('partial-match undo restores only still-matching songs, entries, and holds', () async {
    final second = TrackId(
      await addTrack(
        db,
        source,
        locator: 'cloud-partial-undo',
        status: TrackStatus.remote,
      ),
    );
    final item = await saveAlbum('alb-partial', [remote, second], now: 1000);
    final pl = await addPlaylist(db, uid: 'pl-partial', name: 'Partial');
    await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-remote');
    await addEntry(db, pl, second.value, sortKey: 'a1', uid: 'e-second');

    // Remove both songs together: both entries and both holds get stamp 2000.
    final first = await repo.removeRemote([remote, second], 2000);

    // Re-add and remove `remote` again: `remote`'s old entry & hold STILL carry
    // deleted_at = 2000, while its pending removal guard now holds stamp 2600.
    await repo.addRemote([remote], 2500);
    final newer = await repo.removeRemote([remote], 2600);
    expect(newer.removedAt, 2600);

    // Undoing `first` matches only `second` and must leave `remote` out of
    // Library with both its playlist entry and saved hold still tombstoned.
    await repo.undoRemoteRemoval(first, 3000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(second)).inLibrary, 1);
    expect((await read(remote)).inLibrary, 0);

    final entries = await db.select(db.playlistEntries).get();
    final entryByUid = {for (final e in entries) e.uid: e};
    expect(entryByUid['e-second']!.deletedAt, isNull);
    expect(entryByUid['e-remote']!.deletedAt, 2000);

    final holdSecond =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(second.value),
            ))
            .getSingle();
    final holdRemote =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(holdSecond.deletedAt, isNull);
    expect(holdRemote.deletedAt, 2000);

    // The newer removal for `remote` still undoes cleanly.
    await repo.undoRemoteRemoval(newer, 4000);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    expect((await read(remote)).inLibrary, 1);
    expect((await read(remote)).addedAt, 2500);
  });

  test(
    'partial-match commit deletes only still-matching playlist tombstones',
    () async {
      final second = TrackId(
        await addTrack(
          db,
          source,
          locator: 'cloud-partial-commit',
          status: TrackStatus.remote,
        ),
      );
      final pl = await addPlaylist(
        db,
        uid: 'pl-pcommit',
        name: 'PartialCommit',
      );
      await addEntry(db, pl, remote.value, sortKey: 'a0', uid: 'e-c-remote');
      await addEntry(db, pl, second.value, sortKey: 'a1', uid: 'e-c-second');

      final first = await repo.removeRemote([remote, second], 2000);
      await repo.addRemote([remote], 2500);
      final newer = await repo.removeRemote([remote], 2600);

      await repo.commitRemoteRemoval(first);
      final remaining = await db.select(db.playlistEntries).get();
      expect(remaining.map((e) => e.uid), ['e-c-remote']);
      expect(remaining.single.deletedAt, 2000);

      // The newer removal for `remote` was not consumed by committing `first`.
      await repo.undoRemoteRemoval(newer, 4000);
      expect((await read(remote)).inLibrary, 1);
      expect((await read(remote)).addedAt, 2500);
    },
  );

  test('rolled-back removal publishes nothing and keeps any prior pending removal intact', () async {
    final item = await saveAlbum('alb-rb', [remote], now: 1000);

    // Case 1: no prior pending removal; abort an outer transaction after remove.
    late RemoteRemoval abortedFirst;
    await expectLater(
      db.transaction(() async {
        abortedFirst = await repo.removeRemote([remote], 2000);
        throw StateError('abort-1');
      }),
      throwsStateError,
    );
    expect((await read(remote)).inLibrary, 1);

    // Remove via un-save so the track is out of Library without a removal guard,
    // then replay the aborted receipt: it must not restore membership.
    const ref = (
      sourceUid: 'src:1',
      kind: SavedItemKind.album,
      remoteId: 'alb-rb',
    );
    final unsave = await savedStore.unsave(ref, 2200);
    expect((await read(remote)).inLibrary, 0);
    await repo.undoRemoteRemoval(abortedFirst, 2300);
    expect((await read(remote)).inLibrary, 0);
    await savedStore.undoUnsave(unsave!, 2400);
    expect((await read(remote)).inLibrary, 1);

    // Case 2: a committed pending removal is preserved when a later removal
    // inside an outer transaction rolls back.
    final committed = await repo.removeRemote([remote], 3000);
    await repo.addRemote([remote], 3200);
    late RemoteRemoval abortedSecond;
    await expectLater(
      db.transaction(() async {
        abortedSecond = await repo.removeRemote([remote], 3400);
        throw StateError('abort-2');
      }),
      throwsStateError,
    );
    expect((await read(remote)).inLibrary, 1);

    await repo.undoRemoteRemoval(abortedSecond, 3500);
    final holdBefore =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(holdBefore.deletedAt, 3000);

    await repo.undoRemoteRemoval(committed, 3600);
    await expectLibraryMembershipInvariant(db);
    await expectSavedItemInvariant(db);
    final holdAfter =
        await (db.select(db.savedItemTracks)..where(
              (r) =>
                  r.savedItemId.equals(item.id) &
                  r.trackId.equals(remote.value),
            ))
            .getSingle();
    expect(holdAfter.deletedAt, isNull);
    expect(holdAfter.kept, 1);
  });

  test('monotonic removal stamp is shared per database and isolated across databases', () async {
    await repo.addRemote([remote], 1000);
    final first = await repo.removeRemote([remote], 2000);
    expect(first.removedAt, 2000);

    await repo.addRemote([remote], 2000);
    final secondRepo = MembershipRepository(db);
    final second = await secondRepo.removeRemote([remote], 2000);
    expect(second.removedAt, 2001);

    final otherDb = openTestDb();
    addTearDown(otherDb.close);
    final otherSource = await addSource(otherDb, uid: 'src:other');
    final otherTrack = TrackId(
      await addTrack(
        otherDb,
        otherSource,
        locator: 'cloud-other',
        status: TrackStatus.remote,
      ),
    );
    final otherRepo = MembershipRepository(otherDb);
    await otherRepo.addRemote([otherTrack], 1000);
    final otherRemoval = await otherRepo.removeRemote([otherTrack], 2000);
    expect(otherRemoval.removedAt, 2000);
  });
}
