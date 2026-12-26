import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_ref_import.dart';
import 'package:hilody/src/library/data/cloud/cloud_song_refresh.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody_subsonic/testing.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
import '../cloud/fixture.dart';

import '../../support/test_cloud_connections.dart';

class _CandidateReads extends QueryInterceptor {
  int editedQueries = 0;
  int singleReads = 0;
  final editBatchSizes = <int>[];
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('cloud_gone') &&
        statement.contains('te.track_uid IS NOT NULL')) {
      editedQueries++;
    }
    if (statement.contains('FROM track_edits WHERE track_uid IN')) {
      editBatchSizes.add(args.length);
      if (args.length == 1) singleReads++;
    }
    return executor.runSelect(statement, args);
  }
}

class _GatedScanProvider extends FakeScanProvider {
  _GatedScanProvider({
    required super.files,
    required super.probes,
    required this.onListStart,
    required this.releaseList,
  });

  final void Function() onListStart;
  final Completer<void> releaseList;

  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    onListStart();
    await releaseList.future;
    yield* super.listAll(scope, resume: resume, state: state, cancel: cancel);
  }
}

class _NoopCoverImporter implements CoverImporter {
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async => const CoverImportResult.done(key: 'cover-k');
}

Future<({int sourceId, String sourceUid})> _seedWebDavSource(
  AppDatabase db, {
  required String uid,
  String folderKey = 'music',
}) async {
  final sourceId = await addSource(
    db,
    kind: SourceKind.webdav,
    uid: uid,
    root: 'https://dav.example/root',
  );
  await addMount(db, sourceId, root: 'https://dav.example/root');
  await addRemoteLibraryFolder(db, sourceId, folderKey, folderKey, 1000);
  return (sourceId: sourceId, sourceUid: uid);
}

void main() {
  group('WebDAV listing & enrich concurrency and relocate (file DB)', () {
    late Directory dir;
    late File dbFile;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('hilody_cloud_edits_');
      dbFile = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> listSong(
      AppDatabase db,
      String uid,
      String stem, {
      String etag = 'e1',
    }) async {
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': [
              RemoteEntry(
                locator: 'music/$stem.flac',
                name: '$stem.flac',
                etag: etag,
                fileId: 'fid',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(uid, CancelToken(), full: true);
    }

    for (final scenario in ['second rename', 'failed enrich', 'title only']) {
      test(
        'WebDAV preserves tags without source after rename and $scenario',
        () async {
          final db = AppDatabase.file(dbFile);
          addTearDown(db.close);
          final src = await _seedWebDavSource(db, uid: 'src:no-base');
          await listSong(db, src.sourceUid, 'a');
          final runner = EnrichRunner(
            db,
            (track, _) async => TagRead(
              path: track.locator,
              fields: scenario == 'title only'
                  ? const TagFields(title: 'Song')
                  : const TagFields(
                      title: 'Song',
                      artists: ['Real'],
                      album: 'Album',
                    ),
            ),
          );
          await runner.run(src.sourceUid, CancelToken(), workers: 1);
          final original = await db.select(db.tracks).getSingle();
          await upsertTrackEdit(
            db,
            trackUid: original.uid,
            edits: TrackEdits({TrackEditField.comment: 'Note'}),
            sourceKind: TrackEditSourceKind.file,
            now: 2,
          );
          await listSong(db, src.sourceUid, 'b');
          if (scenario == 'failed enrich') {
            await EnrichRunner(
              db,
              (track, _) async => TagRead(
                path: track.locator,
                error: const NativeFailure(kind: 'corrupt', transient: false),
              ),
            ).run(src.sourceUid, CancelToken(), workers: 1);
          } else {
            await listSong(db, src.sourceUid, 'c');
          }
          final moved = await db.select(db.tracks).getSingle();
          expect(moved.id, original.id);
          expect(
            moved.locator,
            scenario == 'failed enrich' ? 'music/b.flac' : 'music/c.flac',
          );
          expect(
            moved.scanError,
            scenario == 'failed enrich' ? 'corrupt' : null,
          );
          expect(moved.title, 'Song');
          if (scenario != 'title only') {
            expect((moved.artist, moved.album), ('Real', 'Album'));
            expect(
              (await db.select(db.trackArtists).getSingle()).artistName,
              'Real',
            );
          }
        },
      );
    }

    test(
      'a never-read song renamed with new content takes the new file name',
      () async {
        final db = AppDatabase.file(dbFile);
        addTearDown(db.close);
        final src = await _seedWebDavSource(db, uid: 'src:renamed');
        await listSong(db, src.sourceUid, 'a');
        final original = await db.select(db.tracks).getSingle();
        await upsertTrackEdit(
          db,
          trackUid: original.uid,
          edits: TrackEdits({TrackEditField.comment: 'Note'}),
          sourceKind: TrackEditSourceKind.file,
          now: 2,
        );
        await listSong(db, src.sourceUid, 'b', etag: 'e2');
        final moved = await db.select(db.tracks).getSingle();
        expect((moved.id, moved.title), (original.id, 'b'));
      },
    );

    test(
      'an untagged song that was read takes a new file name with new content',
      () async {
        final db = AppDatabase.file(dbFile);
        addTearDown(db.close);
        final src = await _seedWebDavSource(db, uid: 'src:untagged');
        await listSong(db, src.sourceUid, 'a');
        await EnrichRunner(
          db,
          (track, _) async =>
              TagRead(path: track.locator, fields: const TagFields()),
        ).run(src.sourceUid, CancelToken(), workers: 1);
        final original = await db.select(db.tracks).getSingle();
        expect(original.tagsVersion, cloudTagsVersion);
        await upsertTrackEdit(
          db,
          trackUid: original.uid,
          edits: TrackEdits({TrackEditField.comment: 'Note'}),
          sourceKind: TrackEditSourceKind.file,
          now: 2,
        );
        await listSong(db, src.sourceUid, 'b', etag: 'e2');
        final moved = await db.select(db.tracks).getSingle();
        expect(
          (moved.id, moved.title, moved.titleSort, moved.titleSearch),
          (original.id, 'b', 'b', 'b'),
        );
        expect(moved.songKey, songKey(title: 'b', artists: const []));
      },
    );

    test('a second rename keeps a gain and a description', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:extra-only');
      await listSong(db, src.sourceUid, 'a');
      await EnrichRunner(
        db,
        (track, _) async => TagRead(
          path: track.locator,
          fields: const TagFields(description: 'D', rgTrackGain: -3),
        ),
      ).run(src.sourceUid, CancelToken(), workers: 1);
      await upsertTrackEdit(
        db,
        trackUid: (await db.select(db.tracks).getSingle()).uid,
        edits: TrackEdits({TrackEditField.comment: 'Note'}),
        sourceKind: TrackEditSourceKind.file,
        now: 2,
      );
      await listSong(db, src.sourceUid, 'b');
      await listSong(db, src.sourceUid, 'c');
      final extra = decodeExtraTags(
        (await db.select(db.trackDetails).getSingle()).extraTags,
      );
      expect((extra.description, extra.rgTrackGain), ('D', -3));
    });

    test(
      'rename without raw source keeps enriched tags pending reread',
      () async {
        final db = AppDatabase.file(dbFile);
        addTearDown(db.close);
        final src = await _seedWebDavSource(db, uid: 'src:no-base');
        await listSong(db, src.sourceUid, 'a');
        final runner = EnrichRunner(
          db,
          (track, _) async => TagRead(
            path: track.locator,
            fields: const TagFields(
              title: 'Song',
              artists: ['Real'],
              album: 'Album',
            ),
          ),
        );
        await runner.run(src.sourceUid, CancelToken(), workers: 1);
        final original = await db.select(db.tracks).getSingle();
        await upsertTrackEdit(
          db,
          trackUid: original.uid,
          edits: TrackEdits({TrackEditField.comment: 'Note'}),
          sourceKind: TrackEditSourceKind.file,
          now: 2,
        );
        await listSong(db, src.sourceUid, 'b');
        final moved = await db.select(db.tracks).getSingle();
        expect(
          (moved.id, moved.artist, moved.album, moved.tagsVersion),
          (original.id, 'Real', 'Album', 0),
        );
        expect(await runner.run(src.sourceUid, CancelToken(), workers: 1), 1);
        final reread = await db.select(db.tracks).getSingle();
        expect(
          (reread.title, reread.artist, reread.tagsVersion),
          ('Song', 'Real', cloudTagsVersion),
        );
        expect((await db.select(db.trackDetails).getSingle()).comment, 'Note');
      },
    );

    test('rename respects custom artist and language rules', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:custom');
      await listSong(db, src.sourceUid, 'a');
      final rules = LibraryReadRules(
        separators: [';'],
        languageSource: LanguageSource.tagOnly,
      );
      const fields = TagFields(
        title: 'Song',
        artists: ['A/B'],
        album: 'Album',
        detectedLanguage: 'en',
      );
      await EnrichRunner(
        db,
        (track, _) async => TagRead(path: track.locator, fields: fields),
        readRules: () => rules,
      ).run(src.sourceUid, CancelToken(), workers: 1);
      final before = await db.select(db.tracks).getSingle();
      await upsertTrackEdit(
        db,
        trackUid: before.uid,
        edits: TrackEdits({TrackEditField.comment: 'Note'}),
        source: TrackSource.fromTagFields(fields),
        sourceKind: TrackEditSourceKind.file,
        now: 2,
      );
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/b.flac',
                name: 'b.flac',
                etag: 'e1',
                fileId: 'fid',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
        readRules: () => rules,
      ).run(src.sourceUid, CancelToken(), full: true);
      final after = await db.select(db.tracks).getSingle();
      final artists = await db.select(db.trackArtists).get();
      expect(artists.map((a) => a.artistName), ['A/B']);
      expect(
        (after.songKey, after.albumBaseArtistKey, after.language),
        (before.songKey, before.albumBaseArtistKey, before.language),
      );
    });

    test('oversized source clears stale tags before rename', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:large');
      await listSong(db, src.sourceUid, 'a');
      final original = await db.select(db.tracks).getSingle();
      await upsertTrackEdit(
        db,
        trackUid: original.uid,
        edits: TrackEdits({TrackEditField.comment: 'Note'}),
        source: TrackSource.fromTagFields(const TagFields(title: 'Old')),
        sourceKind: TrackEditSourceKind.file,
        now: 2,
      );
      final fields = TagFields(
        title: 'New',
        artists: List.generate(17, (i) => '$i${'a' * 1022}'),
      );
      await EnrichRunner(
        db,
        (track, _) async => TagRead(path: track.locator, fields: fields),
      ).run(src.sourceUid, CancelToken(), workers: 1);
      expect((await db.select(db.tracks).getSingle()).title, 'New');
      expect((await db.select(db.trackEdits).getSingle()).source, isNull);
      await listSong(db, src.sourceUid, 'b');
      final moved = await db.select(db.tracks).getSingle();
      expect((moved.title, moved.tagsVersion), ('New', 0));
    });

    for (final browse in [false, true]) {
      test(
        'WebDAV reclaims edits on first insertion via ${browse ? "browse" : "listing"}',
        () async {
          final db = AppDatabase.file(dbFile);
          addTearDown(db.close);
          final src = await _seedWebDavSource(db, uid: 'src:readd');
          final uid = trackUid(src.sourceUid, 'music/a.flac');
          await upsertTrackEdit(
            db,
            trackUid: uid,
            edits: TrackEdits({TrackEditField.title: 'Saved'}),
            sourceKind: TrackEditSourceKind.file,
            now: 1,
          );
          if (browse) {
            await BrowseTrackWriter(db, traitsOf: testTraitsOf).addToLibrary(
              src.sourceUid,
              [
                CloudSongItem(
                  accountUid: src.sourceUid,
                  locator: 'music/a.flac',
                  relPath: 'music/a.flac',
                  serverTags: const CloudSongTags(title: 'Shown'),
                ),
              ],
            );
          } else {
            await listSong(db, src.sourceUid, 'a');
          }
          final row = await db.select(db.tracks).getSingle();
          expect((row.uid, row.title), (uid, 'Saved'));
          expect((await db.select(db.trackEdits).getSingle()).source, isNull);
        },
      );
    }

    test('WebDAV batches edit lookups for concurrent renames', () async {
      final counter = _CandidateReads();
      final db = AppDatabase(
        NativeDatabase.memory(setup: configureConnection)
            .interceptWith(counter),
      );
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:many');
      Future<void> list(String prefix) async {
        await ListingRunner(
          db,
          FakeScanProvider(
            files: {
              'music': [
                for (var i = 0; i < 20; i++)
                  RemoteEntry(
                    locator: 'music/$prefix$i.flac',
                    name: '$prefix$i.flac',
                    etag: 'etag$i',
                    fileId: 'fid$i',
                    size: 100,
                  ),
              ],
            },
            probes: {'music': const ScanProbe(caps: caps)},
          ),
        ).run(src.sourceUid, CancelToken(), full: true);
      }

      await list('old');
      final uid = trackUid(src.sourceUid, 'music/old0.flac');
      await upsertTrackEdit(
        db,
        trackUid: uid,
        edits: TrackEdits({TrackEditField.title: 'Saved'}),
        sourceKind: TrackEditSourceKind.file,
        now: 1,
      );
      counter.editBatchSizes.clear();
      await list('new');
      expect(counter.editBatchSizes, [20]);
      final moved = await (db.select(
        db.tracks,
      )..where((t) => t.uid.equals(uid))).getSingle();
      expect((moved.locator, moved.title), ('music/new0.flac', 'Saved'));
    });

    test(
      'enrichment retains the full edited description with new gain and date',
      () async {
        final db = AppDatabase.file(dbFile);
        addTearDown(db.close);
        final src = await _seedWebDavSource(db, uid: 'src:desc');
        await listSong(db, src.sourceUid, 'a');
        final row = await db.select(db.tracks).getSingle();
        final description = 'x' * 3510;
        await upsertTrackEdit(
          db,
          trackUid: row.uid,
          edits: TrackEdits({TrackEditField.description: description}),
          sourceKind: TrackEditSourceKind.file,
          now: 1,
        );
        await EnrichRunner(
          db,
          (t, _) async => TagRead(
            path: t.locator,
            fields: const TagFields(
              title: 'Title',
              releaseDate: '2025-01-01',
              rgTrackGain: -5.5,
            ),
          ),
        ).run(src.sourceUid, CancelToken(), workers: 1);
        final extra = decodeExtraTags(
          (await db.select(db.trackDetails).getSingle()).extraTags,
        );
        expect(
          (extra.description, extra.rgTrackGain, extra.releaseDate),
          (description, -5.5, '2025-01-01'),
        );

        // Rows saved before the description reserve can occupy almost 4 KiB.
        final legacy = 'd' * 4060;
        await db.customStatement(
          "UPDATE track_edits SET edits=json_set(edits,'\$.description',?)",
          [legacy],
        );
        await listSong(db, src.sourceUid, 'a', etag: 'e2');
        await EnrichRunner(
          db,
          (t, _) async => TagRead(
            path: t.locator,
            fields: const TagFields(
              title: 'New',
              releaseDate: '2025-01-01',
              rgTrackGain: -6.5,
            ),
          ),
        ).run(src.sourceUid, CancelToken(), workers: 1);
        final legacyBlob =
            (await db.select(db.trackDetails).getSingle()).extraTags;
        expect(decodeExtraTags(legacyBlob).description, legacy);
        expect(legacyBlob!.length, lessThanOrEqualTo(extraTagsMaxBytes));
      },
    );

    test('save and revert raced with WebDAV listing preserve state across reopen without touching source', () async {
      final db = AppDatabase.file(dbFile);
      final src = await _seedWebDavSource(db, uid: 'src:dav-race-list');

      // Initial listing.
      final initialProvider = FakeScanProvider(
        files: {
          'music': const [
            RemoteEntry(
              locator: 'music/song.flac',
              name: 'song.flac',
              etag: 'e1',
              fileId: 'f1',
              size: 100,
            ),
            RemoteEntry(
              locator: 'music/revert.flac',
              name: 'revert.flac',
              etag: 'e1',
              fileId: 'f2',
              size: 100,
            ),
          ],
        },
        probes: {'music': const ScanProbe(caps: caps)},
      );
      await ListingRunner(
        db,
        initialProvider,
      ).run(src.sourceUid, CancelToken(), full: true);

      final song = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/song.flac'))).getSingle();
      final revertTrack = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/revert.flac'))).getSingle();

      // Seed an edit on `revert.flac` that will be deleted before flush.
      await upsertTrackEdit(
        db,
        trackUid: revertTrack.uid,
        edits: TrackEdits({TrackEditField.title: 'Will Be Reverted'}),
        source: TrackSource.fromTagFields(
          const TagFields(title: 'Orig Revert'),
        ),
        sourceKind: TrackEditSourceKind.file,
        now: 1200,
      );

      // Start a second full listing with changed revisions, paused before yield.
      final listStarted = Completer<void>();
      final releaseList = Completer<void>();
      final gated = _GatedScanProvider(
        files: {
          'music': const [
            RemoteEntry(
              locator: 'music/song.flac',
              name: 'song.flac',
              etag: 'e2',
              fileId: 'f1',
              size: 200,
            ),
            RemoteEntry(
              locator: 'music/revert.flac',
              name: 'revert.flac',
              etag: 'e2',
              fileId: 'f2',
              size: 200,
            ),
          ],
        },
        probes: {'music': const ScanProbe(caps: caps)},
        onListStart: () {
          if (!listStarted.isCompleted) listStarted.complete();
        },
        releaseList: releaseList,
      );
      final listFuture = ListingRunner(
        db,
        gated,
      ).run(src.sourceUid, CancelToken(), full: true);
      await listStarted.future;

      // Interleave Save on `song.flac` and Revert on `revert.flac`.
      final savedSource = TrackSource.fromTagFields(
        const TagFields(title: 'Enriched Orig', artists: ['Orig Artist']),
      );
      await upsertTrackEdit(
        db,
        trackUid: song.uid,
        edits: TrackEdits({
          TrackEditField.title: 'User Cloud Title',
          TrackEditField.comment: 'Cloud Note',
        }),
        source: savedSource,
        sourceKind: TrackEditSourceKind.file,
        now: 2000,
      );
      expect(await deleteTrackEdit(db, revertTrack.uid), isTrue);

      releaseList.complete();
      await listFuture;

      Future<void> verify(AppDatabase checkDb) async {
        final songAfter = await (checkDb.select(
          checkDb.tracks,
        )..where((t) => t.id.equals(song.id))).getSingle();
        expect(songAfter.title, 'User Cloud Title');
        expect(songAfter.artist, 'Orig Artist');

        final details = await (checkDb.select(
          checkDb.trackDetails,
        )..where((d) => d.trackId.equals(song.id))).getSingle();
        expect(details.comment, 'Cloud Note');

        // Listing placeholder read must NOT touch track_edits.source.
        final editRow = await (checkDb.select(
          checkDb.trackEdits,
        )..where((e) => e.trackUid.equals(song.uid))).getSingle();
        expect(editRow.updatedAt, 2000);
        expect(
          (decodeTrackSource(editRow.source!) as TrackSourceDecoded).source,
          savedSource,
        );

        // Reverted track must NOT resurrect its deleted edit.
        final revertAfter = await (checkDb.select(
          checkDb.tracks,
        )..where((t) => t.id.equals(revertTrack.id))).getSingle();
        expect(revertAfter.title, 'revert');
        final revertEdit = await (checkDb.select(
          checkDb.trackEdits,
        )..where((e) => e.trackUid.equals(revertTrack.uid))).getSingleOrNull();
        expect(revertEdit, isNull);
      }

      await verify(db);
      await db.close();

      final reopened = AppDatabase.file(dbFile);
      addTearDown(reopened.close);
      await verify(reopened);
    });

    test('WebDAV enrich merges concurrent save inside commit transaction and survives reopen', () async {
      final db = AppDatabase.file(dbFile);
      final src = await _seedWebDavSource(db, uid: 'src:dav-race-enrich');
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/track.flac',
                name: 'track.flac',
                etag: 'e1',
                fileId: 'f1',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final track = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/track.flac'))).getSingle();

      final readStarted = Completer<void>();
      final releaseRead = Completer<TagRead>();
      final enrichFuture = EnrichRunner(db, (t, cancel) {
        if (!readStarted.isCompleted) readStarted.complete();
        return releaseRead.future;
      }).run(src.sourceUid, CancelToken(), workers: 1);
      await readStarted.future;

      // Interleave Save while enrich tag read is in flight.
      await upsertTrackEdit(
        db,
        trackUid: track.uid,
        edits: TrackEdits({
          TrackEditField.title: 'Edited Before Enrich Commit',
        }),
        source: null,
        sourceKind: TrackEditSourceKind.file,
        now: 3000,
      );

      releaseRead.complete(
        const TagRead(
          path: 'music/track.flac',
          fields: TagFields(
            title: 'Server Tag Title',
            artists: ['Server Artist'],
            album: 'Server Album',
          ),
        ),
      );
      expect(await enrichFuture, 1);

      Future<void> verify(AppDatabase checkDb) async {
        final row = await (checkDb.select(
          checkDb.tracks,
        )..where((t) => t.id.equals(track.id))).getSingle();
        expect(row.tagsVersion, cloudTagsVersion);
        expect(row.title, 'Edited Before Enrich Commit');
        expect(row.artist, 'Server Artist');
        expect(row.album, 'Server Album');

        final edit = await (checkDb.select(
          checkDb.trackEdits,
        )..where((e) => e.trackUid.equals(track.uid))).getSingle();
        final source =
            (decodeTrackSource(edit.source!) as TrackSourceDecoded).source;
        expect(source.title, 'Server Tag Title');
        expect(source.artists, ['Server Artist']);
      }

      await verify(db);
      await db.close();

      final reopened = AppDatabase.file(dbFile);
      addTearDown(reopened.close);
      await verify(reopened);
    });

    test('WebDAV relocate A -> B preserves edits on B while new file at A gets salted UID and no edits', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:dav-relocate');

      // 1) List and enrich music/a.flac.
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/a.flac',
                name: 'a.flac',
                etag: 'e1',
                fileId: 'fid-1',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      await EnrichRunner(
        db,
        (t, cancel) async => const TagRead(
          path: 'music/a.flac',
          fields: TagFields(
            title: 'Original A',
            artists: ['Orig Artist'],
            durationMs: 180000,
          ),
        ),
      ).run(src.sourceUid, CancelToken(), workers: 1);

      final origRow = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/a.flac'))).getSingle();
      final originalUid = origRow.uid;

      await upsertTrackEdit(
        db,
        trackUid: originalUid,
        edits: TrackEdits({
          TrackEditField.title: 'Custom Edited A',
          TrackEditField.artist: 'Custom Artist',
        }),
        source: TrackSource.fromTagFields(
          const TagFields(title: 'Original A', artists: ['Orig Artist']),
        ),
        sourceKind: TrackEditSourceKind.file,
        now: 2000,
      );
      // Apply edit once via enrich-like rebuild or update row so initial state has edit.
      await (db.update(db.tracks)..where((t) => t.id.equals(origRow.id))).write(
        TracksCompanion(
          title: const Value('Custom Edited A'),
          titleSearch: Value(searchForm('Custom Edited A')),
          titleSort: Value(sortForm('Custom Edited A')),
          artist: const Value('Custom Artist'),
        ),
      );

      // 2) Move fid-1 from music/a.flac -> music/b.flac (same revision:
      //    exercises _rebuildMovedNameFields via builder).
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/b.flac',
                name: 'b.flac',
                etag: 'e1',
                fileId: 'fid-1',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final moved = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/b.flac'))).getSingle();
      expect(moved.id, origRow.id);
      expect(moved.uid, originalUid);
      expect(moved.title, 'Custom Edited A');
      expect(moved.titleSort, sortForm('Custom Edited A'));
      expect(moved.artist, 'Custom Artist');
      expect(moved.nameKey, groupKey('b'));
      expect(moved.durationMs, 180000);
      expect(moved.tagsVersion, cloudTagsVersion);

      // 3) Place brand-new fid-2 at the old path music/a.flac:
      //    must get a salted UID on the file DB and must NOT inherit edits.
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/b.flac',
                name: 'b.flac',
                etag: 'e1',
                fileId: 'fid-1',
                size: 100,
              ),
              RemoteEntry(
                locator: 'music/a.flac',
                name: 'a.flac',
                etag: 'e-new',
                fileId: 'fid-2',
                size: 250,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final newcomer = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/a.flac'))).getSingle();
      expect(newcomer.id, isNot(origRow.id));
      expect(newcomer.uid, isNot(originalUid));
      expect(newcomer.uid, startsWith('trk:'));
      expect(newcomer.title, 'a');
      expect(newcomer.artist, isNull);

      // 4) Move fid-1 again with CHANGED revision (music/b.flac -> music/c.flac):
      //    writeBatch reads live uid from tracks after relocateTrack and keeps edits.
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/c.flac',
                name: 'c.flac',
                etag: 'e-changed',
                fileId: 'fid-1',
                size: 105,
              ),
              RemoteEntry(
                locator: 'music/a.flac',
                name: 'a.flac',
                etag: 'e-new',
                fileId: 'fid-2',
                size: 250,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final movedAgain = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/c.flac'))).getSingle();
      expect(movedAgain.id, origRow.id);
      expect(movedAgain.uid, originalUid);
      expect(movedAgain.title, 'Custom Edited A');
      expect(movedAgain.artist, 'Custom Artist');
    });

    test('WebDAV relocate on unenriched track (tagsVersion=0) with edits rebuilds via builder and keeps edited title', () async {
      final db = AppDatabase.file(dbFile);
      addTearDown(db.close);
      final src = await _seedWebDavSource(db, uid: 'src:dav-reloc-v0');

      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/raw_name.flac',
                name: 'raw_name.flac',
                etag: 'e1',
                fileId: 'fid-v0',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final orig = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/raw_name.flac'))).getSingle();
      expect(orig.tagsVersion, 0);

      await upsertTrackEdit(
        db,
        trackUid: orig.uid,
        edits: TrackEdits({
          TrackEditField.title: 'User Title Before Enrich',
          TrackEditField.artist: 'User Artist',
        }),
        source: null,
        sourceKind: TrackEditSourceKind.file,
        now: 2000,
      );

      // Relocate with same revision (hits _rebuildMovedNameFields).
      await ListingRunner(
        db,
        FakeScanProvider(
          files: {
            'music': const [
              RemoteEntry(
                locator: 'music/renamed_file.flac',
                name: 'renamed_file.flac',
                etag: 'e1',
                fileId: 'fid-v0',
                size: 100,
              ),
            ],
          },
          probes: {'music': const ScanProbe(caps: caps)},
        ),
      ).run(src.sourceUid, CancelToken(), full: true);

      final moved = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('music/renamed_file.flac'))).getSingle();
      expect(moved.id, orig.id);
      expect(moved.uid, orig.uid);
      expect(moved.title, 'User Title Before Enrich');
      expect(moved.titleSort, sortForm('User Title Before Enrich'));
      expect(moved.artist, 'User Artist');
      expect(moved.nameKey, groupKey('renamed_file'));
      expect(moved.tagsVersion, 0);
    });
  });

  group('Subsonic relink (source matching) and song refresh', () {
    late AppDatabase db;
    late int sourceId;
    const accountUid = 'src:subsonic-edits';

    setUp(() async {
      db = openTestDb();
      sourceId = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: accountUid,
        root: 'https://sub.example',
      );
      await addMount(db, sourceId, root: 'https://sub.example');
    });
    tearDown(() => db.close());

    CloudSongItem subsonicItem({
      required String id,
      required String title,
      required String artist,
      required String album,
      int durationMs = 180000,
      String? revision = 'rev-1',
    }) => CloudSongItem(
      accountUid: accountUid,
      locator: id,
      relPath: '',
      revision: revision,
      serverTags: CloudSongTags(
        title: title,
        artists: [artist],
        album: album,
        durationMs: durationMs,
      ),
    );

    test('Subsonic reclaims edits on first insertion', () async {
      final uid = trackUid(accountUid, 'again');
      await upsertTrackEdit(
        db,
        trackUid: uid,
        edits: TrackEdits({
          TrackEditField.title: 'Saved',
          TrackEditField.comment: 'Note',
        }),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 1,
      );
      await BrowseTrackWriter(db, traitsOf: testTraitsOf).addToLibrary(
        accountUid,
        [
          subsonicItem(
            id: 'again',
            title: 'Original',
            artist: 'Artist',
            album: 'Album',
          ),
        ],
      );
      final row = await db.select(db.tracks).getSingle();
      expect((row.uid, row.title), (uid, 'Saved'));
      expect((await db.select(db.trackDetails).getSingle()).comment, 'Note');
      expect(
        (await db.select(db.trackEdits).getSingle()).source,
        contains('Original'),
      );
    });
    test('relink loads edited candidates once across 501 titles', () async {
      final counter = _CandidateReads();
      final store = AppDatabase(
        NativeDatabase.memory(setup: configureConnection)
            .interceptWith(counter),
      );
      addTearDown(store.close);
      final source = await addSource(
        store,
        kind: SourceKind.subsonic,
        uid: accountUid,
        root: 'https://sub.example',
      );
      await addMount(store, source, root: 'https://sub.example');
      final writer = BrowseTrackWriter(store, traitsOf: testTraitsOf);
      CloudSongItem item(String id, int n) => subsonicItem(
        id: id,
        title: 'Song $n',
        artist: 'Artist',
        album: 'Album',
      );
      await writer.addToLibrary(accountUid, [item('old', 0)]);
      final row = await store.select(store.tracks).getSingle();
      await upsertTrackEdit(
        store,
        trackUid: row.uid,
        edits: TrackEdits({TrackEditField.title: 'Saved'}),
        source: TrackSource.fromTagFields(
          const TagFields(title: 'Song 0', artists: ['Artist'], album: 'Album'),
        ),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 2,
      );
      await store
          .update(store.tracks)
          .write(const TracksCompanion(scanError: Value('cloud_gone')));
      counter
        ..editedQueries = 0
        ..singleReads = 0;
      await writer.addToLibrary(accountUid, [
        for (var i = 0; i < 501; i++) item('new$i', i),
      ]);
      expect((counter.editedQueries, counter.singleReads), (1, 0));
      final moved = await (store.select(
        store.tracks,
      )..where((t) => t.id.equals(row.id))).getSingle();
      expect((moved.locator, moved.title), ('new0', 'Saved'));
    });

    test('Subsonic relink matches raw source values (not edited columns), skips weak signal, and preserves edits', () async {
      final writer = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => 5000,
      );

      Future<Track> byLocator(String locator) => (db.select(
        db.tracks,
      )..where((t) => t.locator.equals(locator))).getSingle();

      // 1) Track A: edited title/artist/comment with authoritative source stored.
      await writer.addToLibrary(accountUid, [
        subsonicItem(
          id: 'old-a',
          title: 'Server Song A',
          artist: 'Server Artist A',
          album: 'Server Album A',
        ),
      ]);
      final trackA = await byLocator('old-a');
      await upsertTrackEdit(
        db,
        trackUid: trackA.uid,
        edits: TrackEdits({
          TrackEditField.title: 'User Renamed A',
          TrackEditField.artist: 'User Artist A',
          TrackEditField.comment: 'My Subsonic Comment',
        }),
        source: TrackSource.fromTagFields(
          const TagFields(
            title: 'Server Song A',
            artists: ['Server Artist A'],
            album: 'Server Album A',
          ),
        ),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 5100,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(trackA.id))).write(
        TracksCompanion(
          title: const Value('User Renamed A'),
          titleSearch: Value(searchForm('User Renamed A')),
          artist: const Value('User Artist A'),
          scanError: const Value('cloud_gone'),
        ),
      );

      // 2) Track B: edited so its displayed columns accidentally match
      //    an incoming song 'Server Song B', while its source is 'Different Song'.
      await writer.addToLibrary(accountUid, [
        subsonicItem(
          id: 'old-b',
          title: 'Different Song',
          artist: 'Different Artist',
          album: 'Different Album',
        ),
      ]);
      final trackB = await byLocator('old-b');
      await upsertTrackEdit(
        db,
        trackUid: trackB.uid,
        edits: TrackEdits({
          TrackEditField.title: 'Server Song B',
          TrackEditField.artist: 'Server Artist B',
          TrackEditField.album: 'Server Album B',
        }),
        source: TrackSource.fromTagFields(
          const TagFields(
            title: 'Different Song',
            artists: ['Different Artist'],
            album: 'Different Album',
          ),
        ),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 5100,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(trackB.id))).write(
        TracksCompanion(
          title: const Value('Server Song B'),
          titleSearch: Value(searchForm('Server Song B')),
          artist: const Value('Server Artist B'),
          album: const Value('Server Album B'),
          scanError: const Value('cloud_gone'),
        ),
      );

      // 3) Track C: has track_edits with source == null (weak signal -> never relink).
      await writer.addToLibrary(accountUid, [
        subsonicItem(
          id: 'old-c',
          title: 'Weak Song C',
          artist: 'Weak Artist C',
          album: 'Weak Album C',
        ),
      ]);
      final trackC = await byLocator('old-c');
      await upsertTrackEdit(
        db,
        trackUid: trackC.uid,
        edits: TrackEdits({TrackEditField.comment: 'No source yet'}),
        source: null,
        sourceKind: TrackEditSourceKind.subsonic,
        now: 5100,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(trackC.id))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );

      // Now add new server IDs for A, B, and C.
      await writer.addToLibrary(accountUid, [
        subsonicItem(
          id: 'new-a',
          title: 'Server Song A',
          artist: 'Server Artist A',
          album: 'Server Album A',
        ),
        subsonicItem(
          id: 'new-b',
          title: 'Server Song B',
          artist: 'Server Artist B',
          album: 'Server Album B',
        ),
        subsonicItem(
          id: 'new-c',
          title: 'Weak Song C',
          artist: 'Weak Artist C',
          album: 'Weak Album C',
        ),
      ]);

      // A relinked to its original row id & uid and kept all edits (incl. comment).
      final afterA = await byLocator('new-a');
      expect(afterA.id, trackA.id);
      expect(afterA.uid, trackA.uid);
      expect(afterA.locator, 'new-a');
      expect(afterA.title, 'User Renamed A');
      expect(afterA.artist, 'User Artist A');
      expect(afterA.album, 'Server Album A');
      final detailsA = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackA.id))).getSingle();
      expect(detailsA.comment, 'My Subsonic Comment');

      // B did NOT falsely relink on edited columns -> inserted a new row.
      final newB = await byLocator('new-b');
      expect(newB.id, isNot(trackB.id));
      final stillGoneB = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackB.id))).getSingle();
      expect(stillGoneB.locator, 'old-b');

      // C had weak signal (null source) -> did NOT relink, inserted a new row.
      final newC = await byLocator('new-c');
      expect(newC.id, isNot(trackC.id));
      final stillGoneC = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackC.id))).getSingle();
      expect(stillGoneC.locator, 'old-c');
    });

    for (final edited in [false, true]) {
      test(
        'same revision composer refresh updates the row and child credits (edited=$edited)',
        () async {
          final server = Server(addTearDown);
          var composer = 'First';
          await server.start(
            (r) => respond(
              r,
              data: {
                'song': {'id': 's1', 'title': 'Raw', 'composer': composer},
              },
            ),
          );
          final id = await addTrack(
            db,
            sourceId,
            locator: 's1',
            title: 'Raw',
            status: TrackStatus.remote,
          );
          if (edited) {
            final track = await db.select(db.tracks).getSingle();
            await upsertTrackEdit(
              db,
              trackUid: track.uid,
              edits: TrackEdits({TrackEditField.title: 'Saved'}),
              sourceKind: TrackEditSourceKind.subsonic,
              now: 1,
            );
          }
          final dir = Directory.systemTemp.createTempSync('sub_refresh_');
          addTearDown(() => dir.deleteSync(recursive: true));
          final refresh = CloudSongRefresh(
            db,
            traitsOf: testTraitsOf,
            providerFor: (_) => server.provider,
            reportAuthFailed: (_) async {},
            covers: CloudCoverRefImport(
              db,
              dir.path,
              importer: _NoopCoverImporter(),
            ),
          );
          await refresh.refresh(id);
          final first = await db.select(db.tracks).getSingle();
          expect(first.composer, composer);
          composer = 'Second';
          await refresh.refresh(id);
          final second = await db.select(db.tracks).getSingle();
          expect(second.revision, first.revision);
          expect(
            (second.title, second.composer, second.composerSearch),
            (edited ? 'Saved' : 'Raw', composer, searchForm(composer)),
          );
          expect(
            (await db.select(db.trackComposers).getSingle()).composerName,
            composer,
          );
          if (edited) {
            expect(
              (await db.select(db.trackEdits).getSingle()).source,
              contains(composer),
            );
          }
        },
      );
    }

    test('save while getSong waits survives reopening the database', () async {
      final dir = Directory.systemTemp.createTempSync('sub_save_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/test.db');
      final store = AppDatabase.file(file);
      final src = await addSource(
        store,
        kind: SourceKind.subsonic,
        uid: accountUid,
        root: 'https://sub.example',
      );
      final id = await addTrack(
        store,
        src,
        locator: 's1',
        title: 'Before',
        status: TrackStatus.remote,
      );
      final track = await store.select(store.tracks).getSingle();
      final server = Server(addTearDown);
      final started = Completer<void>();
      final release = Completer<void>();
      await server.start((r) async {
        started.complete();
        await release.future;
        respond(
          r,
          data: {
            'song': {'id': 's1', 'title': 'After', 'artist': 'Band'},
          },
        );
      });
      final refresh = CloudSongRefresh(
        store,
        traitsOf: testTraitsOf,
        providerFor: (_) => server.provider,
        reportAuthFailed: (_) async {},
        covers: CloudCoverRefImport(
          store,
          dir.path,
          importer: _NoopCoverImporter(),
        ),
      );
      final pending = refresh.refresh(id);
      await started.future;
      await upsertTrackEdit(
        store,
        trackUid: track.uid,
        edits: TrackEdits({TrackEditField.title: 'Saved'}),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 2,
      );
      release.complete();
      await pending;
      await store.close();
      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      final row = await reopened.select(reopened.tracks).getSingle();
      expect((row.title, row.artist), ('Saved', 'Band'));
      expect(
        (await reopened.select(reopened.trackEdits).getSingle()).source,
        contains('After'),
      );
    });

    test('SubsonicSongRefresh merges edits inside transaction and updates source on server change', () async {
      final server = Server(addTearDown);
      await server.start(
        (r) => respond(
          r,
          data: {
            'song': {
              'id': 's1',
              'title': 'Server V2 Title',
              'artist': 'Server V2 Artist',
              'album': 'Server V2 Album',
              'year': 2024,
              'duration': 200,
              'replayGain': {'trackGain': -5.5, 'trackPeak': 0.95},
            },
          },
        ),
      );

      final trackId = await addTrack(
        db,
        sourceId,
        locator: 's1',
        title: 'User Title',
        status: TrackStatus.remote,
      );
      final track = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackId))).getSingle();
      await upsertTrackEdit(
        db,
        trackUid: track.uid,
        edits: TrackEdits({
          TrackEditField.title: 'User Title',
          TrackEditField.comment: 'Edited Note',
          TrackEditField.description: 'Edited Description',
        }),
        source: TrackSource.fromTagFields(
          const TagFields(
            title: 'Server V1 Title',
            artists: ['Server V1 Artist'],
          ),
        ),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 1000,
      );

      final provider = server.provider;
      final cacheDir = Directory.systemTemp.createTempSync('hilody_sub_cov_');
      addTearDown(() => cacheDir.deleteSync(recursive: true));

      final refresher = CloudSongRefresh(
        db,
        traitsOf: testTraitsOf,
        providerFor: (uid) => uid == accountUid ? provider : null,
        reportAuthFailed: (_) async {},
        covers: CloudCoverRefImport(
          db,
          cacheDir.path,
          importer: _NoopCoverImporter(),
        ),
      );
      await refresher.refresh(trackId);

      final updated = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackId))).getSingle();
      expect(updated.title, 'User Title');
      expect(updated.artist, 'Server V2 Artist');
      expect(updated.album, 'Server V2 Album');
      expect(updated.year, 2024);

      final details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackId))).getSingle();
      expect(details.comment, 'Edited Note');
      final extra = decodeExtraTags(details.extraTags);
      expect(extra.description, 'Edited Description');
      expect(extra.rgTrackGain, -5.5);

      final editRow = await (db.select(
        db.trackEdits,
      )..where((e) => e.trackUid.equals(track.uid))).getSingle();
      final source =
          (decodeTrackSource(editRow.source!) as TrackSourceDecoded).source;
      expect(source.title, 'Server V2 Title');
      expect(source.artists, ['Server V2 Artist']);
      expect(source.album, 'Server V2 Album');
    });
  });
}
