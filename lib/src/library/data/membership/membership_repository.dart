import '../../../database/database.dart';
import '../../../database/playlist_entry_sql.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/scan/album_grouping.dart';
import '../scan/album_resolve_pass.dart';
import 'membership_reads.dart';
import 'membership_writes.dart';

class MembershipRepository implements LibraryMembership {
  MembershipRepository(this._db, {this._grouping});
  final AppDatabase _db;
  final AlbumGrouping Function()? _grouping;

  @override
  Future<RemoteAdd> addRemote(Iterable<TrackId> ids, int now) =>
      _db.transaction(() async {
        final added = await addRemoteWrite(_db, ids, now);
        // Only shown songs split albums by id: one with an id, now shown, may
        // change the keys of its name.
        final titles = await _db
            .customSelect(
              'SELECT DISTINCT album_base_title_key AS title FROM tracks '
              'WHERE id IN $jsonEach AND mb_album_id IS NOT NULL '
              'AND album_base_title_key IS NOT NULL',
              variables: [jsonList(ids.map((id) => id.value))],
            )
            .get();
        if (titles.isNotEmpty) {
          await albumResolvePass(
            _db,
            grouping: _grouping?.call() ?? AlbumGrouping.defaults,
            baseTitleKeys: {for (final r in titles) r.read<String>('title')},
          );
        }
        return added;
      });

  @override
  Future<RemoteRemoval> removeRemote(Iterable<TrackId> ids, int now) =>
      _db.transaction(() => removeRemoteWrite(_db, ids, now));

  @override
  Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) => _db.transaction(
    () => removeRemoteConfirmedWrite(_db, ids, now, confirmed: confirmed),
  );

  @override
  Future<void> undoRemoteRemoval(RemoteRemoval receipt, int now) =>
      _db.transaction(() => undoRemoteWrite(_db, receipt, now));

  @override
  Future<void> commitRemoteRemoval(RemoteRemoval receipt) =>
      _db.transaction(() => commitRemoteWrite(_db, receipt));

  @override
  Future<Exclusion> exclude(Iterable<TrackId> ids, int now) =>
      _db.transaction(() => excludeWrite(_db, ids, now));

  @override
  Future<void> undoExclusion(Exclusion receipt) async {
    await restoreWrite(_db, ids: receipt.ids, excludedAt: receipt.excludedAt);
  }

  @override
  Future<int> restore(Iterable<TrackId> ids) => restoreWrite(_db, ids: ids);

  @override
  Future<int> restoreAll() => restoreWrite(_db);

  @override
  Future<MembershipRemoval> excludeOrRemove(Iterable<TrackId> ids, int now) =>
      _db.transaction(() async {
        final selected = ids.toSet();
        return (
          local: await excludeWrite(_db, selected, now),
          remote: await removeRemoteWrite(_db, selected, now),
        );
      });

  @override
  Future<ConfirmedRemoval<MembershipRemoval>> excludeOrRemoveConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) => _db.transaction(() async {
    final selected = ids.toSet();
    final current = await impactQuery(_db, selected);
    if (hasUnconfirmedLoss(current, confirmed)) {
      return RemovalImpactChanged(current);
    }
    return RemovalApplied((
      local: await excludeWrite(_db, selected, now),
      remote: await removeRemoteWrite(_db, selected, now),
    ));
  });

  @override
  Future<void> undoExcludeOrRemove(MembershipRemoval receipt, int now) =>
      _db.transaction(() async {
        await undoExclusion(receipt.local);
        await undoRemoteWrite(_db, receipt.remote, now);
      });

  @override
  Future<MembershipImpact> impactOf(Iterable<TrackId> ids) =>
      _db.transaction(() => impactQuery(_db, ids));

  @override
  Future<Set<TrackId>> inLibraryOf(Iterable<TrackId> ids) =>
      inLibraryOfQuery(_db, ids);

  @override
  Future<SongKinds> kindsOf(SongScope scope) => kindsQuery(_db, scope);

  @override
  Stream<List<ExcludedSong>> watchExcluded() => excludedSongs(_db);

  @override
  Stream<int> watchExcludedCount() => excludedCount(_db);
}
