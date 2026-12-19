import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late MembershipRepository repo;
  late TrackId local, remote;
  setUp(() async {
    db = openTestDb();
    repo = MembershipRepository(db);
    final source = await addSource(db);
    local = TrackId(await addTrack(db, source, locator: 'file'));
    remote = TrackId(
      await addTrack(db, source, locator: 'cloud', status: TrackStatus.remote),
    );
  });
  tearDown(() => db.close());
  Future<Track> read(TrackId id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id.value))).getSingle();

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
}
