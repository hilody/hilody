import 'dart:io';

import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/playlist_entry_sql.dart';
import 'package:kanaru/src/database/track_duplicates.dart';
import 'package:kanaru/src/library/data/playlists/playlist_add_writes.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import 'bench_config.dart';
import 'bench_db.dart';
import 'library_scale_fixture.dart';
import 'library_scan_write_bench.dart';
import 'query_capture.dart';

/// Runs per write path; the median is reported.
const int writeRuns = 3;

const _rules = DuplicateRules(
  losslessCodecs: {'flac'},
  losslessExtensions: {'flac'},
);

/// Scan insert and re-read for every shape of [config] (minutes long, so a
/// part of its own).
Future<List<String>> runScanBench(BenchConfig config, BenchOutput out) async {
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    try {
      await _scanShape(shape, dir, out);
    } finally {
      await dir.delete(recursive: true);
    }
  }
  return const [];
}

Future<void> _scanShape(
  LibraryShape shape,
  Directory dir,
  BenchOutput out,
) async {
  final scans = <ScanTimes>[];
  final scanDir = await Directory('${dir.path}/scan').create(recursive: true);
  for (var i = 0; i < writeRuns; i++) {
    scans.add(await timeScan(scanDir, shape.local));
  }
  _record(
    out,
    'scanInsert',
    shape.name,
    [for (final s in scans) s.insertMs],
    shape.local,
    'scan ${shape.local}',
  );
  _record(
    out,
    'scanReread',
    shape.name,
    [for (final s in scans) s.rereadMs],
    shape.local,
    'scan ${shape.local}',
  );
}

/// Write costs for every shape of [config]: bulk hide of a source and its
/// return, duplicate hiding on and off, saved-queue entries (50 000 local ids
/// and every remote id), a user-playlist add of 10 000 ids. Returns the problems found (an outcome that is not the one measured).
Future<List<String>> runWriteBench(BenchConfig config, BenchOutput out) async {
  final problems = <String>[];
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    try {
      problems.addAll(await _writeShape(shape, dir, out));
    } finally {
      await dir.delete(recursive: true);
    }
  }
  return problems;
}

void _record(
  BenchOutput out,
  String stmt,
  String shape,
  List<double> ms,
  int rows,
  String note,
) {
  out.add(
    BenchRecord(
      stmt: 'write.$stmt',
      shape: shape,
      warmMs: median(ms),
      rows: rows,
      digest: hex64(_text(note)),
      write: true,
    ),
  );
}

/// Digest of a short description of the state a write path ended in.
int _text(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h = (h ^ c) * 0x100000001b3;
  }
  return h;
}

Future<List<String>> _writeShape(
  LibraryShape shape,
  Directory dir,
  BenchOutput out,
) async {
  final problems = <String>[];
  final started = Stopwatch()..start();
  final bench = BenchDb(File('${dir.path}/hilody.db'));
  await bench.open();
  try {
    final db = bench.db;
    if (shape.needsLibraryColumns &&
        !await tracksHaveColumns(db, ['in_library', 'excluded_at'])) {
      out.line(
        'BENCH skip shape=${shape.name}: this schema has no in_library / '
        'excluded_at',
      );
      return problems;
    }
    final seeded = await seedLibraryScale(db, shape: shape);
    out.line('BENCH seeded writes shape=${shape.name}');
    await _dupHiding(db, shape, out);
    await _sourceRemoval(db, seeded.localSourceId, shape, out);
    await _savedQueues(db, shape, out);
    await _playlistAdds(db, shape, out);
  } finally {
    await bench.close();
  }
  out.line(
    'BENCH done writes shape=${shape.name} in ${started.elapsed.inSeconds}s',
  );
  return problems;
}

Future<double> _time(Future<void> Function() body) async {
  final watch = Stopwatch()..start();
  await body();
  return watch.elapsedMicroseconds / 1000;
}

Future<int> _count(AppDatabase db, String where) async {
  final row = await db
      .customSelect('SELECT count(*) AS n FROM tracks WHERE $where')
      .getSingle();
  return row.read<int>('n');
}

/// Duplicate hiding switched on, then off, with about half the local rows in
/// a group of copies. One uncounted cycle first, so every counted run starts
/// from "nothing hidden".
Future<void> _dupHiding(
  AppDatabase db,
  LibraryShape shape,
  BenchOutput out,
) async {
  Future<void> on() => applyDuplicateHiding(db, enabled: true, rules: _rules);
  Future<void> off() => applyDuplicateHiding(db, enabled: false, rules: _rules);
  await on();
  await off();
  final onMs = <double>[];
  final offMs = <double>[];
  var hidden = 0;
  for (var i = 0; i < writeRuns; i++) {
    onMs.add(await _time(on));
    hidden = await _count(db, 'dup_hidden = 1');
    offMs.add(await _time(off));
  }
  _record(out, 'dupHidingOn', shape.name, onMs, hidden, 'hidden $hidden');
  _record(out, 'dupHidingOff', shape.name, offMs, hidden, 'hidden $hidden');
}

/// Removing the local source (every row hidden) and bringing it back.
Future<void> _sourceRemoval(
  AppDatabase db,
  int sourceId,
  LibraryShape shape,
  BenchOutput out,
) async {
  var now = benchNow.millisecondsSinceEpoch;
  Future<void> remove() => removeSource(db, sourceId, ++now);
  Future<void> revive() => reviveSource(
    db,
    sourceId,
    ++now,
    name: 'Music',
    account: null,
    configJson: '{}',
    credentialRef: null,
  );
  // Bringing a source back marks its rows `missing` until the next scan sees
  // them; put them back to `present` (not timed) so every run hides the rows
  // a live library has.
  Future<void> restore() => db.customStatement(
    "UPDATE tracks SET status = 'present', missing_since = NULL "
    "WHERE source_id = $sourceId AND status = 'missing'",
  );
  await remove();
  await revive();
  await restore();
  final removeMs = <double>[];
  final reviveMs = <double>[];
  var hidden = 0;
  for (var i = 0; i < writeRuns; i++) {
    removeMs.add(await _time(remove));
    hidden = await _count(db, "status = 'hidden'");
    reviveMs.add(await _time(revive));
    await restore();
  }
  _record(out, 'sourceHide', shape.name, removeMs, hidden, 'hidden $hidden');
  _record(out, 'sourceUnhide', shape.name, reviveMs, hidden, 'back $hidden');
}

Future<List<int>> _ids(AppDatabase db, String where) async => [
  for (final r
      in await db
          .customSelect('SELECT id FROM tracks WHERE $where ORDER BY id')
          .get())
    r.read<int>('id'),
];

/// Saved-queue rows: a `queue` playlist and its entries (up to 50 000 local
/// ids, then every remote id), in one transaction, through `insertPlaylistRow`
/// and `appendEntries`, the two writes `recordSavedQueue` ends with. Not
/// `recordSavedQueue` itself: its filter and matching steps before the insert
/// grow with library size times queue length and dominate by minutes, and they
/// are not what a change on `playlist_entries` can affect. Each run is a new
/// playlist with its own entries. Remote rows are fewer than 50 000 in every
/// shape: the remote queue holds all of them.
Future<void> _savedQueues(
  AppDatabase db,
  LibraryShape shape,
  BenchOutput out,
) async {
  final size = (50000 * shape.local / 100000).round().clamp(2, 50000);
  final local = await _ids(
    db,
    "uid LIKE 'l-%' AND status = 'present' AND dup_hidden = 0",
  );
  final remote = await _ids(db, "status = 'remote'");
  Future<void> measure(String name, List<int> ids) async {
    final queue = ids.take(size).toList();
    final ms = <double>[];
    var now = benchNow.millisecondsSinceEpoch;
    for (var run = 0; run < writeRuns; run++) {
      ms.add(
        await _time(
          () => db.transaction(() async {
            final id = await insertPlaylistRow(
              db,
              name: 'Queue $name $run',
              now: ++now,
              kind: PlaylistKind.queue,
              savedAt: now,
            );
            await appendEntries(db, id, queue, now);
          }),
        ),
      );
    }
    _record(out, name, shape.name, ms, queue.length, 'queue ${queue.length}');
  }

  await measure('savedQueueLocal', local);
  await measure('savedQueueRemote', remote);
}

/// A user-playlist add of 10 000 ids (a new playlist each run), local and
/// remote.
Future<void> _playlistAdds(
  AppDatabase db,
  LibraryShape shape,
  BenchOutput out,
) async {
  final count = (10000 * shape.local / 100000).round().clamp(2, 10000);
  final local = await _ids(
    db,
    "uid LIKE 'l-%' AND status = 'present' AND dup_hidden = 0",
  );
  final remote = await _ids(db, "status = 'remote'");
  Future<void> measure(String name, List<int> ids) async {
    final take = count.clamp(1, ids.length);
    final ms = <double>[];
    for (var run = 0; run < writeRuns; run++) {
      ms.add(
        await _time(() async {
          await addToPlaylistsWrite(
            db,
            tracks: [for (final id in ids.take(take)) TrackId(id)],
            playlistUids: const [],
            newPlaylistNames: ['Bench $name $run'],
            policy: DuplicatePolicy.skipExisting,
            now: benchNow.millisecondsSinceEpoch + run,
          );
        }),
      );
    }
    _record(out, name, shape.name, ms, take, 'added $take');
  }

  await measure('playlistAddLocal', local);
  await measure('playlistAddRemote', remote);
}
