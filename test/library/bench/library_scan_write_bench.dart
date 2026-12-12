import 'dart:io';

import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/scan/scan_writer.dart';
import 'package:kanaru/src/library/data/scan/track_row_builder.dart';
import 'package:kanaru/src/library/domain/scan/scan_diff.dart';
import 'package:kanaru/src/library/domain/scan/scan_folder.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/storage/domain/local_folder_listing.dart';

import '../../database/support/test_db.dart';
import 'bench_db.dart';
import 'thread_clock.dart';

/// Time of a first scan insert and of a re-read of the unchanged library, in
/// milliseconds, through the real `writeBatch`.
typedef ScanTimes = ({Sample insert, Sample reread, int tracks, String state});

/// One scan of [tracks] files into an empty database file in [dir]: the
/// insert pass, then the re-read pass with the stored rows known.
Future<ScanTimes> timeScan(Directory dir, int tracks) async {
  final bench = BenchDb(File('${dir.path}/scan.db'));
  await bench.open();
  try {
    final db = bench.db;
    const root = '/bench';
    final sourceId = await addSource(db, uid: 'src-bench', root: root);
    await addMount(db, sourceId, root: root);
    final folder = ScanFolder(
      sourceId: sourceId,
      sourceUid: 'src-bench',
      root: root,
    );

    Future<Sample> pass({required bool reread}) async {
      final clock = ThreadClock.now();
      final watch = Stopwatch()..start();
      for (var start = 0; start < tracks; start += writeBatchRows) {
        final end = start + writeBatchRows > tracks
            ? tracks
            : start + writeBatchRows;
        final items = scanItems(
          folder,
          start,
          end,
          storedIdBase: reread ? 1 : null,
        );
        final out = await writeBatch(db, sourceId, items);
        if (out.sourceGone) throw StateError('source gone during the bench');
      }
      watch.stop();
      return Sample(watch.elapsedMicroseconds / 1000, ThreadClock.since(clock));
    }

    final insert = await pass(reread: false);
    final reread = await pass(reread: true);
    return (
      insert: insert,
      reread: reread,
      tracks: tracks,
      state: await _stateOf(db),
    );
  } finally {
    await bench.close();
    // The next run starts from an empty file.
    for (final f in dir.listSync()) {
      f.deleteSync(recursive: true);
    }
  }
}

/// The scan input of files [start] to [end]: what `writeBatch` gets for a
/// first insert, or (with [storedIdBase]) for a re-read where file `i` is
/// stored as row `storedIdBase + i`. Shared by the scan bench and the paired
/// dump, so both feed the real scanner the same files.
List<SnapshotWrite> scanItems(
  ScanFolder folder,
  int start,
  int end, {
  int? storedIdBase,
}) => [
  for (var i = start; i < end; i++)
    SnapshotWrite(
      buildTrackRow(
        folder: folder,
        file: ListedFile(
          locator: 'd${i % 500}/track-$i.mp3',
          sizeBytes: 4000000 + i,
          mtimeMs: 1700000000000 + i,
        ),
        read: TagRead(path: '', fields: scanTagFields(i)),
        now: 5000,
        stored: storedIdBase == null
            ? null
            : StoredTrackRow(
                id: storedIdBase + i,
                locator: 'd${i % 500}/track-$i.mp3',
                status: 'present',
                hasDetails: true,
              ),
      ),
    ),
];

/// Same tag input as the scan bench of the database module: 3 artists, 2
/// composers, 2 genres, drawn from pools so keys repeat across the library.
TagFields scanTagFields(int i) => TagFields(
  title: 'Track $i',
  artists: [
    'Artist ${i % 2000}; Artist ${(i + 7) % 2000}',
    'Artist ${(i + 13) % 2000}',
  ],
  album: 'Album ${i % 8000}',
  albumArtists: ['Artist ${i % 2000}'],
  genres: ['Genre ${i % 50}', 'Genre ${(i + 5) % 50}'],
  composers: ['Composer ${i % 3000}', 'Composer ${(i + 11) % 3000}'],
  year: 2000 + i % 25,
  trackNo: i % 20,
  durationMs: 200000,
);

/// Row counts of `tracks` and the four name tables after a scan.
Future<String> _stateOf(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT (SELECT count(*) FROM tracks) AS t, '
        '(SELECT count(*) FROM track_artists) AS a, '
        '(SELECT count(*) FROM track_album_artists) AS aa, '
        '(SELECT count(*) FROM track_genres) AS g, '
        '(SELECT count(*) FROM track_composers) AS c',
      )
      .getSingle();
  return [for (final v in row.data.values) '$v'].join('/');
}
