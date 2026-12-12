import 'package:drift/drift.dart' show Variable;
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/playlist_entry_sql.dart';
import 'package:kanaru/src/library/data/playlists/playlist_add_writes.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'bench_output.dart';
import 'library_scale_fixture.dart';
import 'library_write_bench.dart';
import 'thread_clock.dart';
import 'write_state.dart';

const _local = "uid LIKE 'l-%' AND status = 'present' AND dup_hidden = 0";

/// Saved-queue rows: a `queue` playlist and its entries (up to 50 000 local
/// ids, then every remote id), in one transaction, through `insertPlaylistRow`
/// and `appendEntries`, the two writes `recordSavedQueue` ends with. Not
/// `recordSavedQueue` itself: its filter and matching steps before the insert
/// grow with library size times queue length and dominate by minutes, and they
/// are not what a change on `playlist_entries` can affect. Each run is a new
/// playlist with its own entries; the entries read back must be the queue.
/// Remote rows are fewer than 50 000 in every shape: the remote queue holds
/// all of them.
Future<List<BenchRecord>> savedQueues(
  AppDatabase db,
  LibraryShape shape,
  StateChecker check,
) async {
  final size = shape.ofNominal(50000);
  final local = await check.ids(_local);
  final remote = await check.ids("status = 'remote'");
  Future<BenchRecord> measure(String name, List<int> ids) async {
    final queue = ids.take(size).toList();
    final ms = <Sample>[];
    final playlists = <int>[];
    var now = benchNow.millisecondsSinceEpoch;
    for (var run = 0; run < writeRuns; run++) {
      ms.add(
        await timeIt(
          () => db.transaction(() async {
            final id = await insertPlaylistRow(
              db,
              name: 'Queue $name $run',
              now: ++now,
              kind: PlaylistKind.queue,
              savedAt: now,
            );
            await appendEntries(db, id, queue, now);
            playlists.add(id);
          }),
        ),
      );
    }
    final state = await check.entries(name, playlists, queue.length);
    return writeRecord(name, shape.name, ms, queue.length, state);
  }

  return [
    await measure('savedQueueLocal', local),
    await measure('savedQueueRemote', remote),
  ];
}

/// A user-playlist add (a new playlist each run) of local songs (10 000) and
/// of remote songs (6 000), each run with its own ids: on a schema where the
/// add puts a remote song in the Library, only the first add of a song does
/// that work, so a repeated slice would time a no-op. Entries read back must
/// be the ids added.
Future<List<BenchRecord>> playlistAdds(
  AppDatabase db,
  LibraryShape shape,
  SeededLibrary seeded,
  StateChecker check,
) async {
  final local = await check.ids(_local);
  final remote = await check.ids("status = 'remote'${notInLibrary(seeded)}");
  Future<BenchRecord> measure(String name, List<int> ids, int count) async {
    final ms = <Sample>[];
    final playlists = <int>[];
    if (ids.length < count * writeRuns) {
      check.problems.add('$name: ${ids.length} ids, need ${count * writeRuns}');
    }
    for (var run = 0; run < writeRuns; run++) {
      final slice = ids.skip(run * count).take(count).toList();
      ms.add(
        await timeIt(() async {
          await addToPlaylistsWrite(
            db,
            tracks: [for (final id in slice) TrackId(id)],
            playlistUids: const [],
            newPlaylistNames: ['Bench $name $run'],
            policy: DuplicatePolicy.skipExisting,
            now: benchNow.millisecondsSinceEpoch + run,
          );
        }),
      );
      final row = await db
          .customSelect(
            'SELECT id FROM playlists WHERE name = ?',
            variables: [Variable.withString('Bench $name $run')],
          )
          .getSingle();
      playlists.add(row.read<int>('id'));
    }
    final state = await check.entries(name, playlists, count);
    return writeRecord(name, shape.name, ms, count, state);
  }

  return [
    await measure('playlistAddLocal', local, shape.ofNominal(10000)),
    await measure('playlistAddRemote', remote, shape.ofNominal(6000)),
  ];
}
