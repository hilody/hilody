import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/detail_queries.dart';
import 'package:kanaru/src/library/data/browse/genre_language_queries.dart';
import 'package:kanaru/src/library/data/scan/scan_writer.dart';
import 'package:kanaru/src/library/data/scan/track_row_builder.dart';
import 'package:kanaru/src/library/domain/scan/scan_diff.dart';
import 'package:kanaru/src/library/domain/scan/scan_folder.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/storage/domain/local_folder_listing.dart';

import '../support/test_db.dart';

/// Tracks written by the bench (the target library size).
final int _tracks =
    int.tryParse(Platform.environment['BENCH_TRACKS'] ?? '') ?? 100000;

/// Prints the cost of a 100k-track scan on a file database with the app's
/// connection setup: first insert, a full re-read of the unchanged library
/// and the Genres list query. Run on demand:
/// `BENCH=1 flutter test test/database/bench/scan_write_bench_test.dart`.
/// CI skips it (no `BENCH`).
void main() {
  final enabled = Platform.environment['BENCH'] == '1';

  test(
    '100k tracks: first scan, re-read, genres list',
    () async {
      final dir = await Directory.systemTemp.createTemp('kanaru-bench-');
      final db = AppDatabase.file(File('${dir.path}/hilody.db'));
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      const root = '/bench';
      final sourceId = await addSource(db, uid: 'src-bench', root: root);
      await addMount(db, sourceId, root: root);
      final folder = ScanFolder(
        sourceId: sourceId,
        sourceUid: 'src-bench',
        root: root,
      );

      Future<Duration> pass({required bool reread}) async {
        final watch = Stopwatch()..start();
        for (var start = 0; start < _tracks; start += writeBatchRows) {
          final end = start + writeBatchRows > _tracks
              ? _tracks
              : start + writeBatchRows;
          final items = [
            for (var i = start; i < end; i++)
              SnapshotWrite(
                buildTrackRow(
                  folder: folder,
                  file: ListedFile(
                    locator: 'd${i % 500}/track-$i.mp3',
                    sizeBytes: 4000000 + i,
                    mtimeMs: 1700000000000 + i,
                  ),
                  read: TagRead(path: '', fields: _fieldsOf(i)),
                  now: 5000,
                  stored: reread
                      ? StoredTrackRow(
                          id: i + 1,
                          locator: 'd${i % 500}/track-$i.mp3',
                          status: 'present',
                          hasDetails: true,
                        )
                      : null,
                ),
              ),
          ];
          final out = await writeBatch(db, sourceId, items);
          expect(out.sourceGone, isFalse);
        }
        return watch.elapsed;
      }

      final insert = await pass(reread: false);
      final reread = await pass(reread: true);
      final times = <int>[];
      var genres = 0;
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        genres = (await genreSummaries(db)).length;
        times.add(watch.elapsedMicroseconds);
      }
      times.sort();
      // Reads that the album-artist table serves: one artist page (own and
      // appears-on albums) and the Artists list with album counts and photos.
      Future<double> median(Future<void> Function() run) async {
        final t = <int>[];
        for (var n = 0; n < 5; n++) {
          final watch = Stopwatch()..start();
          await run();
          t.add(watch.elapsedMicroseconds);
        }
        t.sort();
        return t[2] / 1000;
      }

      final pageMs = await median(
        () async => artistAlbums(db, ArtistKey('artist 5')),
      );
      final listMs = await median(() async => artistSummaries(db));
      // ignore: avoid_print
      print(
        'BENCH tracks=$_tracks insert_ms=${insert.inMilliseconds} '
        'reread_ms=${reread.inMilliseconds} '
        'genres_median_ms=${times[2] / 1000} genres=$genres '
        'artist_albums_median_ms=$pageMs artists_list_median_ms=$listMs',
      );
    },
    skip: enabled ? false : 'set BENCH=1 to run',
    timeout: const Timeout(Duration(hours: 2)),
  );
}

/// Same tag input for every track: 3 artists, 2 composer values, 2 genre
/// values, drawn from pools so keys repeat across the library.
TagFields _fieldsOf(int i) => TagFields(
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
