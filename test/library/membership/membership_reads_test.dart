import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late MembershipRepository repo;
  late TrackId local, remote, other;
  late int source;
  setUp(() async {
    db = openTestDb();
    repo = MembershipRepository(db);
    source = await addSource(db);
    local = TrackId(await addTrack(db, source, locator: 'file'));
    remote = TrackId(
      await addTrack(db, source, locator: 'one', status: TrackStatus.remote),
    );
    other = TrackId(
      await addTrack(db, source, locator: 'two', status: TrackStatus.remote),
    );
  });
  tearDown(() => db.close());

  test(
    'impact counts distinct affected tracks and live user lists only',
    () async {
      await FavoritesRepository(db).setFavorite([remote, local], true);
      final p = await addPlaylist(db, uid: 'mix', name: 'Mix');
      await addEntry(db, p, remote.value, sortKey: 'a0');
      await addEntry(db, p, remote.value, sortKey: 'a1');
      await addEntry(db, p, local.value, sortKey: 'a2');
      for (final kind in [PlaylistKind.queue, PlaylistKind.mood]) {
        await addEntry(
          db,
          await addPlaylist(db, kind: kind),
          remote.value,
          sortKey: 'a0',
        );
      }
      final gone = await addPlaylist(db);
      await addEntry(db, gone, remote.value, sortKey: 'a0');
      await db.customStatement(
        'UPDATE playlists SET deleted_at = 1 WHERE id = ?',
        [gone],
      );
      final ids = [local, remote, other, TrackId(-1)];
      final impact = await repo.impactOf(ids);
      expect(impact.localIds, {local});
      expect(impact.remoteIds, {remote, other});
      expect(impact.remoteInLibrary, {remote});
      expect(impact.favoriteRemote, {remote});
      expect(impact.playlistsByTrack, {
        remote: [(uid: 'mix', name: 'Mix')],
      });
      expect(impact.tracksInPlaylists, 1);
      expect(await repo.inLibraryOf(ids), {remote});
    },
  );

  test(
    'favorite and playlist actions make remote rows visible to scope reads',
    () async {
      const scope = AllSongs();
      Future<List<TrackId>> songs() =>
          songIds(db, scope, SortOrder.by(SortCriterion.title), '');
      expect(await songs(), [local]);
      await FavoritesRepository(db).setFavorite([remote], true);
      expect(await songs(), [local, remote]);
      await PlaylistRepository(db)
          .addToPlaylists(tracks: [other], newPlaylistNames: ['Mine']);
      expect(await songs(), [local, remote, other]);
      expect(await repo.kindsOf(scope), (local: 1, remote: 2));
      expect(await repo.kindsOf(const SongScope.language('eng')), (
        local: 0,
        remote: 0,
      ));
      await repo.exclude([local], 100);
      expect(await repo.kindsOf(scope), (local: 0, remote: 2));
    },
  );

  test('exclusions show present rows newest first, restoreAll also restores missing rows', () async {
    final missing = TrackId(
      await addTrack(
        db,
        source,
        locator: 'missing',
        status: TrackStatus.missing,
      ),
    );
    final next = TrackId(
      await addTrack(db, source, locator: 'next', title: 'Next'),
    );
    await repo.exclude([local], 100);
    await repo.exclude([next, missing], 200);
    final list = await repo.watchExcluded().first;
    expect(list.map((s) => s.id), [next, local]);
    expect(list.first.title, 'Next');
    expect(list.first.excludedAt, 200);
    expect(await repo.watchExcludedCount().first, 2);
    expect(await repo.restoreAll(), 3);
    expect(await repo.watchExcluded().first, isEmpty);
    expect(await repo.watchExcludedCount().first, 0);
  });
}
