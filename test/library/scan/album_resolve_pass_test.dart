import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/data/scan/scan_pipeline.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/scan/track_row_builder.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/scan_folder.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';
import 'support/cover_fixtures.dart';
import 'support/pipeline_fixtures.dart';
import 'support/scan_fixtures.dart';

void main() {
  late AppDatabase db;
  late ScanFolder localFolder;

  setUp(() async {
    db = openTestDb();
    localFolder = await addScanFolder(db, root: '/music');
  });

  tearDown(() => db.close());

  Future<int> insertTrack({
    required ScanFolder folder,
    required String relPath,
    required String title,
    required String album,
    List<String> artists = const ['Artist A'],
    List<String> albumArtists = const [],
    bool? compilation,
    int? year,
    String? mbAlbumId,
    SnapshotStatusPolicy statusPolicy = SnapshotStatusPolicy.derived,
  }) async {
    final built = buildSnapshotRow(
      sourceId: folder.sourceId,
      sourceUid: folder.sourceUid,
      locator: relPath,
      relPath: relPath,
      mtimeMs: 1000,
      sizeBytes: 10000,
      revision: '1000:10000',
      read: TagRead(
        path: folder.pathOf(relPath),
        fields: TagFields(
          title: title,
          album: album,
          artists: artists,
          albumArtists: albumArtists,
          compilation: compilation,
          year: year,
          mbAlbumId: mbAlbumId,
        ),
      ),
      now: 1000,
      tagsVersion: tagsPassVersion,
    );
    final out = await writeBatch(db, folder.sourceId, [
      SnapshotWrite(built),
    ], statusPolicy: statusPolicy);
    return out.snapshotIds.single;
  }

  Future<Track> trackById(int id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id))).getSingle();

  Future<List<String>> ownerKeysOf(int trackId) async {
    final rows = await (db.select(
      db.trackAlbumArtists,
    )..where((r) => r.trackId.equals(trackId))).get();
    rows.sort((a, b) => a.position.compareTo(b.position));
    return [for (final r in rows) r.artistKey];
  }

  group('R1 folder-based album resolution', () {
    test(
      'merges untagged tracks with different artists in same folder into VA',
      () async {
        final t1 = await insertTrack(
          folder: localFolder,
          relPath: 'Comp/01.mp3',
          title: 'S1',
          album: 'Summer Hits',
          artists: ['Alice'],
        );
        final t2 = await insertTrack(
          folder: localFolder,
          relPath: 'Comp/02.mp3',
          title: 'S2',
          album: 'Summer Hits',
          artists: ['Bob'],
        );

        final res = await albumResolvePass(db);
        expect(res.tracksUpdated, 2);

        final r1 = await trackById(t1);
        final r2 = await trackById(t2);
        final expectedVa = vaArtistKey(
          vaAlbumScope(localFolder.sourceId, 'Comp'),
        );
        expect(r1.albumArtistKey, expectedVa);
        expect(r2.albumArtistKey, expectedVa);
        expect(r1.albumBaseArtistKey, 'alice');
        expect(r2.albumBaseArtistKey, 'bob');
        expect(await ownerKeysOf(t1), isEmpty);
        expect(await ownerKeysOf(t2), isEmpty);
      },
    );

    test(
      'different folders stay separate albums (including VA from tag)',
      () async {
        final t1 = await insertTrack(
          folder: localFolder,
          relPath: 'DirA/01.mp3',
          title: 'S1',
          album: 'Hits',
          artists: ['Alice'],
          albumArtists: ['Various Artists'],
        );
        final t2 = await insertTrack(
          folder: localFolder,
          relPath: 'DirB/01.mp3',
          title: 'S2',
          album: 'Hits',
          artists: ['Bob'],
          albumArtists: ['Various Artists'],
        );

        await albumResolvePass(db);

        final r1 = await trackById(t1);
        final r2 = await trackById(t2);
        expect(isVaArtistKey(r1.albumArtistKey!), isTrue);
        expect(isVaArtistKey(r2.albumArtistKey!), isTrue);
        expect(r1.albumArtistKey, isNot(r2.albumArtistKey));
        expect(await ownerKeysOf(t1), isEmpty);
        expect(await ownerKeysOf(t2), isEmpty);
      },
    );

    test('CD1 and CD2 subfolders stay separate albums (R1)', () async {
      final cd1a = await insertTrack(
        folder: localFolder,
        relPath: 'Box/CD1/01.mp3',
        title: 'S1',
        album: 'Box Set',
        artists: ['Alice'],
      );
      final cd1b = await insertTrack(
        folder: localFolder,
        relPath: 'Box/CD1/02.mp3',
        title: 'S2',
        album: 'Box Set',
        artists: ['Bob'],
      );
      final cd2a = await insertTrack(
        folder: localFolder,
        relPath: 'Box/CD2/01.mp3',
        title: 'S3',
        album: 'Box Set',
        artists: ['Carol'],
      );
      final cd2b = await insertTrack(
        folder: localFolder,
        relPath: 'Box/CD2/02.mp3',
        title: 'S4',
        album: 'Box Set',
        artists: ['Dave'],
      );

      await albumResolvePass(db);

      final k1a = (await trackById(cd1a)).albumArtistKey!;
      final k1b = (await trackById(cd1b)).albumArtistKey!;
      final k2a = (await trackById(cd2a)).albumArtistKey!;
      final k2b = (await trackById(cd2b)).albumArtistKey!;
      expect(k1a, k1b);
      expect(k2a, k2b);
      expect(k1a, isNot(k2a));
    });

    test('folder with > 50 tracks is not merged (R3)', () async {
      final ids = <int>[];
      for (var i = 0; i < albumResolveMaxFolderTracks + 1; i++) {
        ids.add(
          await insertTrack(
            folder: localFolder,
            relPath: 'Dump/t${i.toString().padLeft(3, '0')}.mp3',
            title: 'Song $i',
            album: 'Singles',
            artists: ['Artist $i'],
          ),
        );
      }

      final res = await albumResolvePass(db);
      expect(res.tracksUpdated, 0);
      expect((await trackById(ids.first)).albumArtistKey, 'artist 0');
      expect((await trackById(ids.last)).albumArtistKey, 'artist 50');
    });

    test('root folder (no parent dir) is not merged (R3)', () async {
      final t1 = await insertTrack(
        folder: localFolder,
        relPath: '01.mp3',
        title: 'S1',
        album: 'Loose',
        artists: ['Alice'],
      );
      final t2 = await insertTrack(
        folder: localFolder,
        relPath: '02.mp3',
        title: 'S2',
        album: 'Loose',
        artists: ['Bob'],
      );

      final res = await albumResolvePass(db);
      expect(res.tracksUpdated, 0);
      expect((await trackById(t1)).albumArtistKey, 'alice');
      expect((await trackById(t2)).albumArtistKey, 'bob');
    });

    test('common artist across every track becomes owner (R3)', () async {
      final t1 = await insertTrack(
        folder: localFolder,
        relPath: 'Main/01.mp3',
        title: 'S1',
        album: 'Sky Tour',
        artists: ['Sơn Tùng', 'Snoop Dogg'],
      );
      final t2 = await insertTrack(
        folder: localFolder,
        relPath: 'Main/02.mp3',
        title: 'S2',
        album: 'Sky Tour',
        artists: ['Kay Trần', 'Sơn Tùng'],
      );

      await albumResolvePass(db);

      final r1 = await trackById(t1);
      final r2 = await trackById(t2);
      expect(r1.albumArtistKey, 'sơn tùng');
      expect(r2.albumArtistKey, 'sơn tùng');
      expect(await ownerKeysOf(t1), ['sơn tùng']);
      expect(await ownerKeysOf(t2), ['sơn tùng']);
    });

    test('online/plugin/missing tracks are excluded from R1', () async {
      // Missing local track does not trigger R1 with a present track.
      final p1 = await insertTrack(
        folder: localFolder,
        relPath: 'Mix/01.mp3',
        title: 'S1',
        album: 'Mix',
        artists: ['Alice'],
      );
      final m2 = await insertTrack(
        folder: localFolder,
        relPath: 'Mix/02.mp3',
        title: 'S2',
        album: 'Mix',
        artists: ['Bob'],
      );
      await markTracksMissing(db, [m2], 2000);

      // Plugin source tracks are excluded from R1.
      final pluginSourceId = await db
          .into(db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: 'src_plugin',
              kind: SourceKind.plugin,
              name: 'Plugin',
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(
              sourceId: Value(pluginSourceId),
              enabled: const Value(true),
              addedAt: 1000,
            ),
          );
      final pluginFolder = ScanFolder(
        sourceId: pluginSourceId,
        sourceUid: 'src_plugin',
        root: '',
      );
      final o1 = await insertTrack(
        folder: pluginFolder,
        relPath: 'Mix/01',
        title: 'O1',
        album: 'Mix',
        artists: ['Carol'],
      );
      final o2 = await insertTrack(
        folder: pluginFolder,
        relPath: 'Mix/02',
        title: 'O2',
        album: 'Mix',
        artists: ['Dave'],
      );

      await albumResolvePass(db);

      expect((await trackById(p1)).albumArtistKey, 'alice');
      expect((await trackById(m2)).albumArtistKey, 'bob');
      expect((await trackById(o1)).albumArtistKey, 'carol');
      expect((await trackById(o2)).albumArtistKey, 'dave');
    });

    test('reverts R1 VA back to base artist and restores owner when track goes missing', () async {
      final t1 = await insertTrack(
        folder: localFolder,
        relPath: 'Comp/01.mp3',
        title: 'S1',
        album: 'Revert',
        artists: ['Alice'],
      );
      final t2 = await insertTrack(
        folder: localFolder,
        relPath: 'Comp/02.mp3',
        title: 'S2',
        album: 'Revert',
        artists: ['Bob'],
      );

      await albumResolvePass(db);
      expect(isVaArtistKey((await trackById(t1)).albumArtistKey!), isTrue);
      expect(await ownerKeysOf(t1), isEmpty);

      await markTracksMissing(db, [t2], 2000);
      await albumResolvePass(db, baseTitleKeys: {'revert'});

      expect((await trackById(t1)).albumArtistKey, 'alice');
      expect(await ownerKeysOf(t1), ['alice']);
    });
  });

  group('R2 MusicBrainz album id split', () {
    test(
      'splits when all visible tracks have mb_album_id with >= 2 distinct ids',
      () async {
        final t1 = await insertTrack(
          folder: localFolder,
          relPath: 'Q1/01.mp3',
          title: 'S1',
          album: 'Greatest Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          mbAlbumId: 'MB-111',
        );
        final t2 = await insertTrack(
          folder: localFolder,
          relPath: 'Q2/01.mp3',
          title: 'S2',
          album: 'Greatest Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          mbAlbumId: 'MB-222',
        );

        await albumResolvePass(db);

        expect(
          (await trackById(t1)).albumTitleKey,
          'greatest hits${albumKeySeparator}mmb-111',
        );
        expect(
          (await trackById(t2)).albumTitleKey,
          'greatest hits${albumKeySeparator}mmb-222',
        );
      },
    );

    test('does not split when one track is missing mb_album_id', () async {
      final t1 = await insertTrack(
        folder: localFolder,
        relPath: 'Q1/01.mp3',
        title: 'S1',
        album: 'Greatest Hits',
        artists: ['Queen'],
        albumArtists: ['Queen'],
        mbAlbumId: 'MB-111',
      );
      final t2 = await insertTrack(
        folder: localFolder,
        relPath: 'Q2/01.mp3',
        title: 'S2',
        album: 'Greatest Hits',
        artists: ['Queen'],
        albumArtists: ['Queen'],
      );

      final res = await albumResolvePass(db);
      expect(res.tracksUpdated, 0);
      expect((await trackById(t1)).albumTitleKey, 'greatest hits');
      expect((await trackById(t2)).albumTitleKey, 'greatest hits');
    });

    test(
      'rescanning one track of an R2 album keeps both albums split',
      () async {
        final t1 = await insertTrack(
          folder: localFolder,
          relPath: 'Q1/01.mp3',
          title: 'S1',
          album: 'Greatest Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          mbAlbumId: 'MB-111',
        );
        final t2 = await insertTrack(
          folder: localFolder,
          relPath: 'Q2/01.mp3',
          title: 'S2',
          album: 'Greatest Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          mbAlbumId: 'MB-222',
        );

        await albumResolvePass(db);

        // Re-write only t1 (as a partial rescan does: resets album_title_key to base).
        await insertTrack(
          folder: localFolder,
          relPath: 'Q1/01.mp3',
          title: 'S1 edited',
          album: 'Greatest Hits',
          artists: ['Queen'],
          albumArtists: ['Queen'],
          mbAlbumId: 'MB-111',
        );
        expect((await trackById(t1)).albumTitleKey, 'greatest hits');

        // Run incremental pass for the touched base title key.
        await albumResolvePass(db, baseTitleKeys: {'greatest hits'});

        expect(
          (await trackById(t1)).albumTitleKey,
          'greatest hits${albumKeySeparator}mmb-111',
        );
        expect(
          (await trackById(t2)).albumTitleKey,
          'greatest hits${albumKeySeparator}mmb-222',
        );
      },
    );
  });

  group('AlbumGrouping switches and idempotency', () {
    test(
      'byAlbumArtist off collapses artist key to empty and skips R1',
      () async {
        final t1 = await insertTrack(
          folder: localFolder,
          relPath: 'A/01.mp3',
          title: 'S1',
          album: 'Blue',
          artists: ['Alice'],
        );
        final t2 = await insertTrack(
          folder: localFolder,
          relPath: 'B/01.mp3',
          title: 'S2',
          album: 'Blue',
          artists: ['Bob'],
        );

        await runLibraryPasses(
          db,
          grouping: const AlbumGrouping(byAlbumArtist: false),
        );
        expect((await trackById(t1)).albumArtistKey, '');
        expect((await trackById(t2)).albumArtistKey, '');

        // Turning back on restores base keys cleanly.
        await runLibraryPasses(
          db,
          grouping: const AlbumGrouping(byAlbumArtist: true),
        );
        expect((await trackById(t1)).albumArtistKey, 'alice');
        expect((await trackById(t2)).albumArtistKey, 'bob');
      },
    );

    test('byYear separates tracks by year and empty year', () async {
      final t1 = await insertTrack(
        folder: localFolder,
        relPath: 'A/01.mp3',
        title: 'S1',
        album: 'Blue',
        artists: ['Alice'],
        year: 2020,
      );
      final t2 = await insertTrack(
        folder: localFolder,
        relPath: 'A/02.mp3',
        title: 'S2',
        album: 'Blue',
        artists: ['Alice'],
      );

      await runLibraryPasses(db, grouping: const AlbumGrouping(byYear: true));
      expect(
        (await trackById(t1)).albumTitleKey,
        'blue${albumKeySeparator}y2020',
      );
      expect((await trackById(t2)).albumTitleKey, 'blue${albumKeySeparator}y');
    });

    test(
      'idempotent: running twice produces zero updates on second run',
      () async {
        await insertTrack(
          folder: localFolder,
          relPath: 'Comp/01.mp3',
          title: 'S1',
          album: 'Comp',
          artists: ['Alice'],
          year: 2020,
          mbAlbumId: 'mb-1',
        );
        await insertTrack(
          folder: localFolder,
          relPath: 'Comp/02.mp3',
          title: 'S2',
          album: 'Comp',
          artists: ['Bob'],
          year: 2020,
          mbAlbumId: 'mb-2',
        );

        const grouping = AlbumGrouping(byAlbumArtist: true, byYear: true);
        final first = await albumResolvePass(db, grouping: grouping);
        expect(first.tracksUpdated, 2);

        final second = await albumResolvePass(db, grouping: grouping);
        expect(second.tracksUpdated, 0);
        expect(second.ownersUpdated, 0);
      },
    );
  });

  group('runScanPass integration', () {
    test('runs albumResolvePass in finally before countsForFinished', () async {
      final cache = makeCacheDir();
      writeLayoutMarker(cache);
      addTearDown(() => cache.deleteSync(recursive: true));

      final catalog = MapCatalog({
        '/music': listingOf('/music', ['Comp/01.mp3', 'Comp/02.mp3']),
      });
      final reader = FakeTagReader()
        ..byName['01.mp3'] = const TagRead(
          path: '',
          fields: TagFields(title: 'S1', album: 'OST', artists: ['Alice']),
        )
        ..byName['02.mp3'] = const TagRead(
          path: '',
          fields: TagFields(title: 'S2', album: 'OST', artists: ['Bob']),
        );
      final out = await runScanPass(
        pipelineDeps(
          db,
          catalog: catalog,
          reader: reader,
          maker: FakeCoverMaker(),
          cache: cache,
        ),
        ScanSession(),
        StatusLog().hooks(),
      );
      expect(out.completed, isTrue);
      // After R1 merges both tracks into one VA album, counts sees 1 album (not 2).
      expect(out.counts?.albums, 1);
      expect(out.counts?.tracks, 2);
    });

    test(
      'runs albumResolvePass even when stopped after first folder',
      () async {
        final cache = makeCacheDir();
        writeLayoutMarker(cache);
        addTearDown(() => cache.deleteSync(recursive: true));
        await addScanFolder(db, uid: 'src-2', root: '/music2');

        final catalog = MapCatalog({
          '/music': listingOf('/music', ['Comp/01.mp3', 'Comp/02.mp3']),
          '/music2': listingOf('/music2', ['Other/03.mp3']),
        });
        var stop = false;
        final reader = FakeTagReader()
          ..byName['01.mp3'] = const TagRead(
            path: '',
            fields: TagFields(title: 'S1', album: 'OST', artists: ['Alice']),
          )
          ..byName['02.mp3'] = const TagRead(
            path: '',
            fields: TagFields(title: 'S2', album: 'OST', artists: ['Bob']),
          )
          ..onRead = (paths) async {
            if (paths.any((p) => p.startsWith('/music2'))) stop = true;
          };
        final out = await runScanPass(
          pipelineDeps(
            db,
            catalog: catalog,
            reader: reader,
            maker: FakeCoverMaker(),
            cache: cache,
          ),
          ScanSession(),
          ScanHooks(onStatus: (_) {}, shouldStop: () => stop),
        );
        expect(out.stopped, isTrue);
        // Even though stopped before folder 2, tracks written in folder 1 were
        // resolved into one VA album by `finally`.
        final tracks = await db.select(db.tracks).get();
        expect(tracks.length, 2);
        expect(
          tracks.every((t) => isVaArtistKey(t.albumArtistKey ?? '')),
          isTrue,
        );
      },
    );
  });
}
