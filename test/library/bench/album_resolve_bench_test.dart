import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';
import 'bench_config.dart';

/// Benchmark for [albumResolvePass] across 100,000 tracks.
///
/// Run with:
/// ```
/// BENCH=1 flutter test test/library/bench/album_resolve_bench_test.dart
/// ```
void main() {
  final config = BenchConfig.fromEnvironment();
  final skip = config.enabled ? false : BenchConfig.skipMessage;

  test(
    'albumResolvePass: 100k tracks full, idempotent, byYear, incremental',
    () async {
      final db = openTestDb();
      addTearDown(db.close);

      final sourceId = await db
          .into(db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: 'src_bench',
              kind: SourceKind.local,
              name: 'Bench',
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );

      const totalTracks = 100000;
      final setupSw = Stopwatch()..start();

      // Bulk-insert 100k tracks in batches of 500 inside one transaction.
      // Breakdown:
      // - 0..79,999: 8,000 normal tagged albums (10 tracks each)
      // - 80,000..89,999: 1,000 untagged R1 folders (10 tracks each, multi-artist)
      // - 90,000..94,999: 500 VA-tagged albums (10 tracks each)
      // - 95,000..98,999: 200 R2 MBID titles x 2 releases x 10 tracks
      // - 99,000..99,999: 10 flat folders x 100 tracks (> 50, skipped by R3)
      await db.transaction(() async {
        const chunk = 500;
        for (var start = 0; start < totalTracks; start += chunk) {
          final trackSql = StringBuffer(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'title_sort, title_search, album, album_artist, '
            'album_artist_key, album_title_key, '
            'album_base_artist_key, album_base_title_key, '
            'year, mb_album_id, status, lib, added_at, updated_at) VALUES ',
          );
          final trackVars = <Variable>[];
          final artistRows = <(int, String, String)>[];

          for (var i = 0; i < chunk; i++) {
            final idx = start + i;
            if (i > 0) trackSql.write(', ');
            trackSql.write(
              '(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1000, 1000)',
            );

            late String relPath;
            late String album;
            String? albumArtist;
            late String baseArtistKey;
            late String baseTitleKey;
            int? year;
            String? mbid;
            late String trackArtistKey;
            late String trackArtistName;

            if (idx < 80000) {
              final alb = idx ~/ 10;
              relPath = 'Normal/Album$alb/t${idx % 10}.mp3';
              album = 'Album $alb';
              albumArtist = 'Artist ${alb % 2000}';
              baseArtistKey = 'artist ${alb % 2000}';
              baseTitleKey = 'album $alb';
              year = 1990 + (alb % 35);
              trackArtistKey = baseArtistKey;
              trackArtistName = albumArtist;
            } else if (idx < 90000) {
              final off = idx - 80000;
              final folder = off ~/ 10;
              final pos = off % 10;
              relPath = 'Comp/Dir$folder/t$pos.mp3';
              album = 'Comp $folder';
              albumArtist = null;
              trackArtistKey = 'singer ${(folder * 10 + pos) % 5000}';
              trackArtistName = 'Singer ${(folder * 10 + pos) % 5000}';
              baseArtistKey = trackArtistKey;
              baseTitleKey = 'comp $folder';
              year = 2000 + (folder % 25);
            } else if (idx < 95000) {
              final off = idx - 90000;
              final folder = off ~/ 10;
              final pos = off % 10;
              relPath = 'VaTag/Dir$folder/t$pos.mp3';
              album = 'VA Hits ${folder % 100}';
              albumArtist = 'Various Artists';
              baseArtistKey = vaArtistKey();
              baseTitleKey = 'va hits ${folder % 100}';
              year = 2010 + (folder % 15);
              trackArtistKey = 'va_singer $pos';
              trackArtistName = 'VA Singer $pos';
            } else if (idx < 99000) {
              final off = idx - 95000;
              final titleIdx = off ~/ 20;
              final release = (off ~/ 10) % 2;
              final pos = off % 10;
              relPath = 'Mbid/T${titleIdx}_R$release/t$pos.mp3';
              album = 'Greatest $titleIdx';
              albumArtist = 'Band $titleIdx';
              baseArtistKey = 'band $titleIdx';
              baseTitleKey = 'greatest $titleIdx';
              year = 2000 + release;
              mbid = 'mb-$titleIdx-$release';
              trackArtistKey = baseArtistKey;
              trackArtistName = albumArtist;
            } else {
              final off = idx - 99000;
              final folder = off ~/ 100;
              final pos = off % 100;
              relPath = 'Flat/Dump$folder/t$pos.mp3';
              album = 'Dump $folder';
              albumArtist = null;
              trackArtistKey = 'flat_singer $pos';
              trackArtistName = 'Flat Singer $pos';
              baseArtistKey = trackArtistKey;
              baseTitleKey = 'dump $folder';
            }

            trackVars.addAll([
              Variable.withString('trk_$idx'),
              Variable.withInt(sourceId),
              Variable.withString(relPath),
              Variable.withString(relPath),
              Variable.withString('Song $idx'),
              Variable.withString('song $idx'),
              Variable.withString('song $idx'),
              Variable.withString(album),
              albumArtist == null
                  ? const Variable<String>(null)
                  : Variable.withString(albumArtist),
              Variable.withString(baseArtistKey),
              Variable.withString(baseTitleKey),
              Variable.withString(baseArtistKey),
              Variable.withString(baseTitleKey),
              year == null ? const Variable<int>(null) : Variable.withInt(year),
              mbid == null
                  ? const Variable<String>(null)
                  : Variable.withString(mbid),
              const Variable<String>(TrackStatus.present),
            ]);
            artistRows.add((idx + 1, trackArtistKey, trackArtistName));
          }

          await db.customInsert(trackSql.toString(), variables: trackVars);

          final taSql = StringBuffer(
            'INSERT INTO track_artists (track_id, artist_key, artist_name, position) VALUES ',
          );
          final taVars = <Variable>[];
          for (var i = 0; i < artistRows.length; i++) {
            if (i > 0) taSql.write(', ');
            taSql.write('(?, ?, ?, 0)');
            taVars.addAll([
              Variable.withInt(artistRows[i].$1),
              Variable.withString(artistRows[i].$2),
              Variable.withString(artistRows[i].$3),
            ]);
          }
          await db.customInsert(taSql.toString(), variables: taVars);
        }
      });
      setupSw.stop();

      // 1. Full initial pass
      final fullSw = Stopwatch()..start();
      final fullRes = await albumResolvePass(db);
      fullSw.stop();
      expect(fullRes.tracksUpdated, 10000 + 5000 + 4000);

      // 2. Idempotent second pass (no-op)
      final noopSw = Stopwatch()..start();
      final noopRes = await albumResolvePass(db);
      noopSw.stop();
      expect(noopRes.tracksUpdated, 0);

      // 3. Toggle byYear = true (all 100k tracks change)
      final yearSw = Stopwatch()..start();
      final yearRes = await albumResolvePass(
        db,
        grouping: const AlbumGrouping(byAlbumArtist: true, byYear: true),
      );
      yearSw.stop();
      expect(yearRes.tracksUpdated, totalTracks);

      // 4. Incremental pass (10 baseTitleKeys)
      final incSw = Stopwatch()..start();
      final incRes = await albumResolvePass(
        db,
        grouping: const AlbumGrouping(byAlbumArtist: true, byYear: true),
        baseTitleKeys: {
          'album 0',
          'album 1',
          'comp 0',
          'comp 1',
          'va hits 0',
          'greatest 0',
          'greatest 1',
          'dump 0',
          'album 100',
          'album 200',
        },
      );
      incSw.stop();
      expect(incRes.tracksUpdated, 0);

      // ignore: avoid_print
      print(
        'BENCH album_resolve (100k tracks): '
        'setup=${setupSw.elapsedMilliseconds}ms '
        'full_initial=${fullSw.elapsedMilliseconds}ms (updated=${fullRes.tracksUpdated}) '
        'full_noop=${noopSw.elapsedMilliseconds}ms '
        'full_byYear=${yearSw.elapsedMilliseconds}ms (updated=${yearRes.tracksUpdated}) '
        'incremental_10=${incSw.elapsedMilliseconds}ms',
      );
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
