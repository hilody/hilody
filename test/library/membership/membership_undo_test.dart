import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late MembershipRepository repo;
  late FavoritesRepository favorites;
  late int source;
  late TrackId id;
  var now = 2000;
  setUp(() async {
    now = 2000;
    db = openTestDb();
    repo = MembershipRepository(db);
    favorites = FavoritesRepository(db, now: () => now);
    source = await addSource(db, uid: 'src:1');
    id = TrackId(
      await addTrack(db, source, locator: 'song', status: TrackStatus.remote),
    );
    await repo.addRemote([id], 1500);
  });
  tearDown(() => db.close());
  Future<Track> read() => db.select(db.tracks).getSingle();
  Future<List<String>> live() async =>
      (await db
              .customSelect(
                'SELECT uid FROM playlist_entries WHERE deleted_at IS NULL ORDER BY sort_key, uid',
              )
              .get())
          .map((row) => row.read<String>('uid'))
          .toList();

  test('remove and undo restore favorite, duplicate entries, order and original date', () async {
    await favorites.setFavorite([id], true);
    for (final uid in ['first', 'second', 'deleted', 'queue', 'mood']) {
      final p = await addPlaylist(
        db,
        uid: uid,
        kind: ['queue', 'mood'].contains(uid) ? uid : null,
      );
      await addEntry(db, p, id.value, sortKey: 'a0', uid: uid);
      if (uid == 'first') {
        await addEntry(db, p, id.value, sortKey: 'a2', uid: 'repeat');
      }
      if (uid == 'deleted') {
        await db.customStatement(
          'UPDATE playlists SET deleted_at = 1 WHERE id = ?',
          [p],
        );
      }
    }
    final before = await live();
    final receipt = await repo.removeRemote([id], 3000);
    expect(receipt.oldAddedAt, {id: 1500});
    expect(
      receipt.playlists.map((p) => p.playlistUid),
      unorderedEquals(['favorites', 'first', 'second']),
    );
    expect(
      receipt,
      RemoteRemoval({id: 1500}, receipt.playlists, removedAt: 3000),
    );
    expect(() => receipt.oldAddedAt.clear(), throwsUnsupportedError);
    expect(() => receipt.playlists.clear(), throwsUnsupportedError);
    expect(() => receipt.heldRows.clear(), throwsUnsupportedError);
    expect(await live(), ['deleted', 'mood', 'queue']);
    expect(await favorites.watchIds().first, isEmpty);
    expect((await read()).inLibrary, 0);
    expect((await repo.removeRemote([id], 3500)).oldAddedAt, isEmpty);
    await repo.undoRemoteRemoval(receipt, 4000);
    expect(await live(), before);
    expect(await favorites.watchIds().first, {id});
    expect((await read()).addedAt, 1500);
    expect((await read()).inLibrary, 1);
  });

  test('a new favorite wins over an older undo', () async {
    await favorites.setFavorite([id], true);
    final receipt = await repo.removeRemote([id], 3000);
    now = 4000;
    await favorites.setFavorite([id], true);
    await repo.undoRemoteRemoval(receipt, 5000);
    expect((await read()).addedAt, 4000);
    expect(await live(), hasLength(1));
    expect(await favorites.watchIds().first, {id});
  });

  test('removal restarts GC grace even without a playlist reference', () async {
    const lateTime = remoteGraceMs * 10;
    final receipt = await repo.removeRemote([id], lateTime);
    expect((await read()).updatedAt, lateTime);
    expect(await collectOrphanTracks(db, now: lateTime + 1), 0);
    await repo.undoRemoteRemoval(receipt, lateTime + 2);
    expect((await read()).lib, 1);
    expect((await read()).addedAt, 1500);
  });

  test('uncommitted tombstones pin an invisible row until committed', () async {
    await favorites.setFavorite([id], true);
    final receipt = await repo.removeRemote([id], 3000);
    expect((await read()).lib, 0);
    expect((await db.select(db.playlistEntries).getSingle()).deletedAt, 3000);
    expect(await collectOrphanTracks(db, now: remoteGraceMs + 4000), 0);
    await repo.commitRemoteRemoval(receipt);
    expect(await db.select(db.playlistEntries).get(), isEmpty);
    expect(await collectOrphanTracks(db, now: remoteGraceMs + 4000), 1);
  });

  test(
    'RemoteRemoval equality and hashCode include heldRows and removedAt',
    () async {
      await db.transaction(
        () => saveItemWrite(
          db,
          sourceId: source,
          sourceUid: 'src:1',
          kind: SavedItemKind.album,
          remoteId: 'alb-eq',
          snapshot: const SavedItemSnapshot(
            title: 'Album',
            artistLine: 'Artist',
            trackCount: 1,
            capped: false,
          ),
          ids: [id],
          complete: true,
          capped: false,
          now: 1800,
          createIfMissing: true,
        ),
      );
      final item = await db.select(db.savedItems).getSingle();
      final receipt = await repo.removeRemote([id], 3000);
      final same = RemoteRemoval(
        {id: 1500},
        receipt.playlists,
        heldRows: [(itemId: item.id, trackId: id)],
        removedAt: 3000,
      );
      final diffRows = RemoteRemoval(
        {id: 1500},
        receipt.playlists,
        heldRows: [(itemId: item.id + 1, trackId: id)],
        removedAt: 3000,
      );
      final diffTime = RemoteRemoval(
        {id: 1500},
        receipt.playlists,
        heldRows: [(itemId: item.id, trackId: id)],
        removedAt: 3001,
      );
      expect(receipt, same);
      expect(receipt.hashCode, same.hashCode);
      expect(receipt, isNot(diffRows));
      expect(receipt.hashCode, isNot(diffRows.hashCode));
      expect(receipt, isNot(diffTime));
      expect(receipt.hashCode, isNot(diffTime.hashCode));
      expect(() => receipt.heldRows.clear(), throwsUnsupportedError);
    },
  );

  for (final sameClock in [false, true]) {
    test(
      'stale undo and commit ignore a later removal (${sameClock ? 'equal' : 'different'} timestamps)',
      () async {
        await favorites.setFavorite([id], true);
        final pl = await addPlaylist(db, uid: 'mix', name: 'Mix');
        await addEntry(db, pl, id.value, sortKey: 'a0', uid: 'e1');

        final first = await repo.removeRemote([id], 3000);
        await repo.undoRemoteRemoval(first, 3500);

        final secondInput = sameClock ? 3000 : 4000;
        final expectedSecondStamp = sameClock ? 3001 : 4000;
        final second = await repo.removeRemote([id], secondInput);
        expect(second.removedAt, expectedSecondStamp);
        expect(first.removedAt, isNot(second.removedAt));
        expect(first, isNot(second));

        // Stale undo with first must restore neither membership nor entries.
        await repo.undoRemoteRemoval(first, 5000);
        expect((await read()).inLibrary, 0);
        expect(await live(), isEmpty);

        // Stale commit with first must not delete second's tombstones.
        await repo.commitRemoteRemoval(first);
        final tombstones = await db.select(db.playlistEntries).get();
        expect(tombstones, hasLength(2));
        expect(
          tombstones.every((e) => e.deletedAt == expectedSecondStamp),
          isTrue,
        );

        // Second receipt still undoes cleanly.
        await repo.undoRemoteRemoval(second, 5500);
        expect((await read()).inLibrary, 1);
        expect((await read()).addedAt, 1500);
        expect(await live(), hasLength(2));
        expect(await favorites.watchIds().first, {id});
      },
    );
  }

  test('replacing track_details extra_tags during the undo window does not disable playlist restoration', () async {
    final pl = await addPlaylist(db, uid: 'mix', name: 'Mix');
    await addEntry(db, pl, id.value, sortKey: 'a0', uid: 'e1');

    final receipt = await repo.removeRemote([id], 2000);
    expect(await live(), isEmpty);
    expect((await read()).inLibrary, 0);

    await repo.addRemote([id], 2500);
    expect((await read()).inLibrary, 1);

    final replacement = encodeExtraTags(description: 'refreshed tag');
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(id.value),
        extraTags: Value(replacement),
      ),
    );

    await repo.undoRemoteRemoval(receipt, 3000);
    expect(await live(), ['e1']);
    expect((await read()).inLibrary, 1);
    expect((await read()).addedAt, 2500);
    final details = await (db.select(
      db.trackDetails,
    )..where((d) => d.trackId.equals(id.value))).getSingle();
    expect(decodeExtraTags(details.extraTags).description, 'refreshed tag');
  });

  test('metadata-only track updated_at refresh during the undo window does not disable Undo', () async {
    final pl = await addPlaylist(db, uid: 'mix', name: 'Mix');
    await addEntry(db, pl, id.value, sortKey: 'a0', uid: 'e1');

    final receipt = await repo.removeRemote([id], 2000);
    await db.customStatement('UPDATE tracks SET updated_at = ? WHERE id = ?', [
      3000,
      id.value,
    ]);
    expect((await read()).updatedAt, 3000);

    await repo.undoRemoteRemoval(receipt, 4000);
    expect((await read()).inLibrary, 1);
    expect((await read()).addedAt, 1500);
    expect(await live(), ['e1']);
  });
}
