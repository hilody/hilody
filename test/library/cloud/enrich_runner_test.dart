import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_redo.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/native_cloud_media.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart'
    as library_passes;
import 'package:hilody/src/library/data/scan/native_cover_maker.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/cover_read.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/media/domain/cover_colors.dart' as media;
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/scan_probe.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import '../../database/support/test_db.dart';
import '../../storage/subsonic/server.dart' as subsonic_server;
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import 'fixture.dart';

class Covers extends Fixture {
  int requests = 0;
  final errors = <String, SourceError>{};
  final fetched = <String>[];
  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async {
    fetched.add(locator);
    if (errors[locator] case final error?) return Err(error);
    return Ok(Uint8List.fromList([++requests]));
  }
}

void main() {
  late Covers f;
  late String uid;
  Future<Track> row() => f.db.select(f.db.tracks).getSingle();
  setUp(() async {
    f = Covers();
    addTearDown(f.db.close);
    uid = await f.add();
    await f.repo.addLibraryFolder(uid, '');
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [const RemoteEntry(locator: 'song.mp3', name: 'song')];
    await ListingRunner(f.db, f).run(uid, CancelToken());
  });
  for (final cover in [false, true]) {
    test(
      '${cover ? "cover" : "tag"} errors skip files and leave retries behind new work',
      () async {
        final errors = {
          'song.mp3': SourceError.fromStatus(403),
          'gone': SourceError.fromStatus(404),
          'bad': SourceError.fromStatus(500),
        };
        if (cover) f.errors.addAll(errors);
        f.files['']!.addAll([
          for (final name in ['gone', 'bad', 'good'])
            RemoteEntry(locator: name, name: name),
        ]);
        await ListingRunner(f.db, f).run(uid, CancelToken());
        final reads = <String>[];
        final runner = EnrichRunner(f.db, (track, _) async {
          reads.add(track.locator);
          if (!cover && errors.containsKey(track.locator)) {
            throw errors[track.locator]!;
          }
          return TagRead(path: track.locator);
        }, covers: cover ? CloudCoverRedo(f.db, f, (_) async => 'key') : null);
        expect(await runner.run(uid, CancelToken(), workers: 1), 1);
        for (final track in await f.db.select(f.db.tracks).get()) {
          expect(
            cover ? track.coverScanVersion : track.tagsVersion,
            track.locator == 'good' ? greaterThan(0) : equals(0),
          );
        }
        f.files['']!.add(const RemoteEntry(locator: 'new', name: 'new'));
        await ListingRunner(f.db, f).run(uid, CancelToken());
        final calls = cover ? f.fetched : reads;
        calls.clear();
        await runner.run(uid, CancelToken(), workers: 1);
        expect(calls.first, 'new');
        expect(calls.skip(1), unorderedEquals(errors.keys));
      },
    );
  }
  for (final kind in [
    SourceErrorKind.cancelled,
    SourceErrorKind.rateLimited,
    SourceErrorKind.offline,
    SourceErrorKind.timeout,
    SourceErrorKind.unreachable,
  ]) {
    test('a file request stops the pass on $kind', () async {
      final error = SourceError(kind);
      f.files['']!.add(const RemoteEntry(locator: 'next.mp3', name: 'next'));
      await ListingRunner(f.db, f).run(uid, CancelToken());
      var calls = 0;
      final runner = EnrichRunner(f.db, (_, _) async {
        calls++;
        throw error;
      });
      final cancel = CancelToken();
      await expectLater(
        runner.run(uid, cancel, workers: 1),
        throwsA(same(error)),
      );
      expect(calls, 1);
      expect(cancel.isCancelled, isTrue);
    });
  }
  test('revision changed during read discards obsolete tags', () async {
    final runner = EnrichRunner(f.db, (track, _) async {
      await f.db.customStatement("UPDATE tracks SET revision='new'");
      return TagRead(
        path: track.locator,
        fields: const TagFields(title: 'obsolete'),
      );
    });
    expect(await runner.run(uid, CancelToken()), 0);
    expect((await row()).title, 'song');
    expect((await row()).tagsVersion, 0);
  });
  test(
    'transient failure retries next pass, permanent failure settles',
    () async {
      var requests = 0;
      final runner = EnrichRunner(
        f.db,
        (track, _) async => TagRead(
          path: track.locator,
          error: NativeFailure(kind: 'bad', transient: requests++ == 0),
        ),
      );
      await runner.run(uid, CancelToken());
      expect((await row()).tagsVersion, 0);
      await runner.run(uid, CancelToken());
      expect((await row()).scanError, 'bad');
      expect((await row()).tagsVersion, greaterThan(0));
      await runner.run(uid, CancelToken());
      expect(requests, 2);
    },
  );
  test('cache eviction refreshes only cover', () async {
    var reads = 0;
    final covers = CloudCoverRedo(
      f.db,
      f,
      (bytes) async => 'cover${bytes.first}',
    );
    final runner = EnrichRunner(f.db, (track, _) async {
      reads++;
      return TagRead(
        path: track.locator,
        fields: const TagFields(title: 'Title'),
      );
    }, covers: covers);
    expect(await runner.run(uid, CancelToken()), 1);
    expect((await row()).title, 'Title');
    expect((await row()).coverKey, 'cover1');
    await runner.run(uid, CancelToken());
    expect(f.requests, 1);
    await covers.evicted('cover1');
    await runner.run(uid, CancelToken());
    expect((await row()).coverKey, 'cover2');
    expect(reads, 1);
  });
  test('NativeCloudMedia.saveCover persists extracted cover colors', () async {
    final dir = await Directory.systemTemp.createTemp('native-cloud-media-');
    addTearDown(() => dir.delete(recursive: true));
    final cloudMedia = NativeCloudMedia(
      dir,
      db: f.db,
      coverMaker: _ColorMaker(
        key: 'bb/0123456789abcdef0123456789abcdef',
        colors: const media.CoverColors(
          seed: 0xFF335577,
          palette: [0xFF335577, 0xFF99BBDD],
        ),
      ),
    );
    final key = await cloudMedia.saveCover(Uint8List.fromList([0x89, 0x50]));
    expect(key, 'bb/0123456789abcdef0123456789abcdef');
    final stored = await coverColorsFor(f.db, key);
    expect(stored, isNotNull);
    expect(stored!.seed, 0xFF335577);
    expect(stored.colors, [0xFF335577, 0xFF99BBDD]);
    expect(stored.version, media.coverColorsVersion);
  });
  test(
    'pendingTracks selects evicted saved remote WebDAV rows with a cover key',
    () async {
      final track = await row();
      await f.db.customStatement(
        "UPDATE tracks SET status='remote', in_library=1, tags_version=?, "
        "cover_key='aa/0123456789abcdef0123456789abcdef', cover_scan_version=0 "
        'WHERE id=?',
        [cloudTagsVersion, track.id],
      );
      final pending = await pendingTracks(
        f.db,
        track.sourceId,
        includePresent: false,
      );
      expect(pending.map((t) => t.id), [track.id]);
    },
  );
  test('recoverEvictedCloudCovers schedules WebDAV present and remote rows separately from Subsonic', () async {
    const davPresentKey = 'aa/0123456789abcdef0123456789abcdef';
    const davRemoteKey = 'bb/0123456789abcdef0123456789abcdef';
    const subsonicKey = 'cc/0123456789abcdef0123456789abcdef';

    final presentTrack = await row();
    await f.db.customStatement(
      'UPDATE tracks SET cover_key=?, cover_scan_version=? WHERE id=?',
      [davPresentKey, cloudCoverVersion, presentTrack.id],
    );

    final davRemoteSource = await addSource(
      f.db,
      kind: SourceKind.webdav,
      uid: 'dav-remote-only',
    );
    final davRemoteTrack = await addTrack(
      f.db,
      davRemoteSource,
      locator: 'remote/song.flac',
      status: TrackStatus.remote,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? WHERE id=?',
      [davRemoteKey, cloudCoverVersion, davRemoteTrack],
    );

    final subSource = await addSource(
      f.db,
      kind: SourceKind.subsonic,
      uid: 'sub-account',
    );
    final subTrack = await addTrack(
      f.db,
      subSource,
      locator: 'song-42',
      status: TrackStatus.remote,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? WHERE id=?',
      [subsonicKey, cloudCoverVersion, subTrack],
    );
    await upsertTrackDetails(
      f.db,
      TrackDetailsCompanion(
        trackId: Value(subTrack),
        coverSrc: const Value('al-42'),
      ),
    );

    final scheduledPresent = <String>[];
    final recoveredDavRemote = <String>[];
    final recoveredSubsonic = <(int, String, String)>[];

    await recoverEvictedCloudCovers(
      f.db,
      [davPresentKey, davRemoteKey, subsonicKey, 'not-a-valid-key'],
      cancel: CancelToken(),
      scheduleWebDavPresent: (accountUid, _) async {
        scheduledPresent.add(accountUid);
      },
      recoverWebDavRemote: (accountUid, _) async {
        recoveredDavRemote.add(accountUid);
      },
      recoverSubsonicRemote: (sourceId, accountUid, ref, _) async {
        recoveredSubsonic.add((sourceId, accountUid, ref));
      },
    );

    expect(scheduledPresent, [uid]);
    expect(recoveredDavRemote, ['dav-remote-only']);
    expect(recoveredSubsonic, [(subSource, 'sub-account', 'al-42')]);

    final updated = {
      for (final t in await f.db.select(f.db.tracks).get()) t.id: t,
    };
    expect(updated[presentTrack.id]!.coverScanVersion, 0);
    expect(updated[davRemoteTrack]!.coverScanVersion, 0);
    expect(updated[subTrack]!.coverScanVersion, 0);
  });
  test(
    'cloudSyncProvider reacts to coverMissesProvider and recovers evicted WebDAV cover on next regular sync',
    () async {
      const oldKey = 'dd/0123456789abcdef0123456789abcdef';
      const newKey = 'ee/0123456789abcdef0123456789abcdef';
      final track = await row();
      await f.db.customStatement(
        'UPDATE tracks SET tags_version=?, cover_key=?, cover_scan_version=? WHERE id=?',
        [cloudTagsVersion, oldKey, cloudCoverVersion, track.id],
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
          cloudServicesProvider.overrideWithValue((
            factory: (kind, address, user, {password, storedAuth}) => f,
            decode: (locator, _) async => TagRead(path: locator),
            saveCover: (_) async => newKey,
            metered: () => false,
          )),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(cloudSyncProvider);
      await until(() async => controller.status(uid).lastSyncAt != null);
      container.read(coverMissesProvider).report(oldKey);
      await until(() async => (await row()).coverScanVersion == 0);
      await controller.trigger(uid);
      expect((await row()).coverKey, newKey);
      expect((await row()).coverScanVersion, cloudCoverVersion);
    },
  );
  test(
    'one failed remote recovery cancelling its token does not stop other accounts or later miss batches',
    () async {
      const keyA = 'a1/0123456789abcdef0123456789abcdef';
      const keyB = 'b2/0123456789abcdef0123456789abcdef';
      const keyC = 'c3/0123456789abcdef0123456789abcdef';

      final uidA = await f.add('webdav', 'https://fail-a.example/dav');
      final uidB = await f.add('webdav', 'https://ok-b.example/dav');
      final srcA = (await (f.db.select(
        f.db.sources,
      )..where((s) => s.uid.equals(uidA))).getSingle()).id;
      final srcB = (await (f.db.select(
        f.db.sources,
      )..where((s) => s.uid.equals(uidB))).getSingle()).id;

      final trackA = await addTrack(
        f.db,
        srcA,
        locator: 'remote/a.mp3',
        status: TrackStatus.remote,
      );
      final trackB = await addTrack(
        f.db,
        srcB,
        locator: 'remote/b.mp3',
        status: TrackStatus.remote,
      );
      final trackC = await addTrack(
        f.db,
        srcB,
        locator: 'remote/c.mp3',
        status: TrackStatus.remote,
      );
      for (final (id, key) in [
        (trackA, keyA),
        (trackB, keyB),
        (trackC, keyC),
      ]) {
        await f.db.customStatement(
          'UPDATE tracks SET in_library=1, tags_version=0, cover_key=?, cover_scan_version=? WHERE id=?',
          [key, cloudCoverVersion, id],
        );
      }

      final disposeCancel = CancelToken();
      final seenTokens = <(String, bool)>[];
      final failingRunner = EnrichRunner(
        f.db,
        (_, _) async => throw const SourceError(SourceErrorKind.offline),
      );

      // First batch: account A's EnrichRunner throws offline and cancels the
      // job token passed to it; account B must still run with a fresh token.
      await recoverEvictedCloudCovers(
        f.db,
        [keyA, keyB],
        cancel: disposeCancel,
        recoverWebDavRemote: (accountUid, jobCancel) async {
          seenTokens.add((accountUid, jobCancel.isCancelled));
          if (accountUid == uidA) {
            await failingRunner.run(accountUid, jobCancel);
          }
        },
      );

      expect(disposeCancel.isCancelled, isFalse);
      expect(disposeCancel.listenerCount, 0);
      expect(seenTokens, unorderedEquals([(uidA, false), (uidB, false)]));

      // Second miss batch with the same parent token must still run.
      final secondBatch = <(String, bool)>[];
      await recoverEvictedCloudCovers(
        f.db,
        [keyC],
        cancel: disposeCancel,
        recoverWebDavRemote: (accountUid, jobCancel) async {
          secondBatch.add((accountUid, jobCancel.isCancelled));
        },
      );
      expect(secondBatch, [(uidB, false)]);
      expect(disposeCancel.listenerCount, 0);

      // Cancelling the parent dispose token propagates to an in-flight job.
      await f.db.customStatement(
        'UPDATE tracks SET cover_scan_version=? WHERE id=?',
        [cloudCoverVersion, trackC],
      );
      final started = Completer<void>();
      final release = Completer<void>();
      CancelToken? inFlightToken;
      final running = recoverEvictedCloudCovers(
        f.db,
        [keyC],
        cancel: disposeCancel,
        recoverWebDavRemote: (_, jobCancel) async {
          inFlightToken = jobCancel;
          started.complete();
          await release.future;
        },
      );
      await started.future;
      expect(inFlightToken!.isCancelled, isFalse);
      disposeCancel.cancel();
      expect(inFlightToken!.isCancelled, isTrue);
      release.complete();
      await running;
      expect(disposeCancel.listenerCount, 0);
    },
  );
  test(
    'cloudSyncProvider recovers another Subsonic account and later miss batch after one failure',
    () async {
      const keyFail = 'd4/0123456789abcdef0123456789abcdef';
      const keyOk = 'e5/0123456789abcdef0123456789abcdef';
      const keyBatch2 = 'f6/0123456789abcdef0123456789abcdef';
      final cacheDir = await Directory.systemTemp.createTemp('sub-redo-');
      addTearDown(() => cacheDir.delete(recursive: true));

      final subCalls = <String>[];
      final failServer = subsonic_server.Server();
      await failServer.start((r) {
        subCalls.add('fail:${r.uri.queryParameters['id']}');
        r.response.statusCode = 500;
      });
      final okServer = subsonic_server.Server();
      await okServer.start((r) {
        subCalls.add('ok:${r.uri.queryParameters['id']}');
        r.response.statusCode = 200;
        r.response.headers.set('content-type', 'text/plain');
        r.response.write('not-an-image');
      });

      final uidFail = await f.add('subsonic', 'https://sub-fail.example');
      final uidOk = await f.add('subsonic', 'https://sub-ok.example');
      final srcFail = (await (f.db.select(
        f.db.sources,
      )..where((s) => s.uid.equals(uidFail))).getSingle()).id;
      final srcOk = (await (f.db.select(
        f.db.sources,
      )..where((s) => s.uid.equals(uidOk))).getSingle()).id;

      Future<int> seedSub(int srcId, String loc, String key, String ref) async {
        final id = await addTrack(
          f.db,
          srcId,
          locator: loc,
          status: TrackStatus.remote,
        );
        await f.db.customStatement(
          'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? WHERE id=?',
          [key, cloudCoverVersion, id],
        );
        await upsertTrackDetails(
          f.db,
          TrackDetailsCompanion(trackId: Value(id), coverSrc: Value(ref)),
        );
        return id;
      }

      await seedSub(srcFail, 'sf-1', keyFail, 'ref-fail');
      await seedSub(srcOk, 'so-1', keyOk, 'ref-ok-1');
      await seedSub(srcOk, 'so-2', keyBatch2, 'ref-ok-2');

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
          cloudServicesProvider.overrideWithValue((
            factory: (kind, address, user, {password, storedAuth}) {
              if (kind == SourceKind.subsonic) {
                return address.host == 'sub-fail.example'
                    ? SubsonicProvider(failServer.client)
                    : SubsonicProvider(okServer.client);
              }
              return f;
            },
            decode: (locator, _) async => TagRead(path: locator),
            saveCover: (_) async => keyOk,
            metered: () => false,
          )),
        ],
      );
      addTearDown(container.dispose);
      container.read(cloudSyncProvider);

      container.read(coverMissesProvider).report(keyFail);
      container.read(coverMissesProvider).report(keyOk);
      await until(
        () async =>
            subCalls.contains('fail:ref-fail') &&
            subCalls.contains('ok:ref-ok-1'),
      );

      // Second miss batch still runs cleanly.
      container.read(coverMissesProvider).report(keyBatch2);
      await until(() async => subCalls.contains('ok:ref-ok-2'));
    },
  );
  test(
    'EnrichRunner without runLibraryPasses does not regroup local albums',
    () async {
      final localSource = await addSource(
        f.db,
        kind: SourceKind.local,
        uid: 'local-enrich-1',
      );
      final baseKey = groupKey('Shared Album');
      Future<int> insertLocal(String locator, int year) async {
        final id = await addTrack(
          f.db,
          localSource,
          locator: locator,
          title: 'Local $year',
          now: 1000,
        );
        await f.db.customStatement(
          'UPDATE tracks SET album=?, album_base_title_key=?, album_title_key=?, '
          'artist=?, album_artist=?, album_artist_key=?, year=? WHERE id=?',
          [
            'Shared Album',
            baseKey,
            baseKey,
            'Artist A',
            'Artist A',
            groupKey('Artist A'),
            year,
            id,
          ],
        );
        return id;
      }

      final id2020 = await insertLocal('/local/2020.flac', 2020);
      final id2024 = await insertLocal('/local/2024.flac', 2024);
      await library_passes.runLibraryPasses(
        f.db,
        grouping: const AlbumGrouping(byAlbumArtist: false, byYear: true),
        baseTitleKeys: {baseKey},
      );
      final key2020 = albumTitleKeyWith(
        baseTitleKey: baseKey,
        byYear: true,
        year: 2020,
      );
      final key2024 = albumTitleKeyWith(
        baseTitleKey: baseKey,
        byYear: true,
        year: 2024,
      );

      final runner = EnrichRunner(
        f.db,
        (track, _) async => TagRead(
          path: track.locator,
          fields: const TagFields(
            title: 'Cloud Song',
            artists: ['Artist A'],
            album: 'Shared Album',
            albumArtists: ['Artist A'],
          ),
        ),
      );
      expect(await runner.run(uid, CancelToken()), 1);

      final local2020 = await (f.db.select(
        f.db.tracks,
      )..where((t) => t.id.equals(id2020))).getSingle();
      final local2024 = await (f.db.select(
        f.db.tracks,
      )..where((t) => t.id.equals(id2024))).getSingle();
      expect(local2020.albumTitleKey, key2020);
      expect(local2024.albumTitleKey, key2024);
      expect(local2020.albumArtistKey, '');
    },
  );
  test(
    'cover eviction miss does not clear user pause even when status moved away from enrichPaused',
    () async {
      const oldKey = 'dd/0123456789abcdef0123456789abcdef';
      const newKey = 'ee/0123456789abcdef0123456789abcdef';
      final track = await row();
      await f.db.customStatement(
        'UPDATE tracks SET tags_version=?, cover_key=?, cover_scan_version=? WHERE id=?',
        [cloudTagsVersion, oldKey, cloudCoverVersion, track.id],
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
          cloudServicesProvider.overrideWithValue((
            factory: (kind, address, user, {password, storedAuth}) => f,
            decode: (locator, _) async => TagRead(path: locator),
            saveCover: (_) async => newKey,
            metered: () => false,
          )),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(cloudSyncProvider);
      await until(() async => controller.status(uid).lastSyncAt != null);

      await controller.pauseEnrich(uid);
      // Move phase away from enrichPaused while the internal pause flag stays set.
      controller.reportError(uid, const SourceError(SourceErrorKind.offline));
      expect(controller.status(uid).phase, SyncPhase.failed);

      container.read(coverMissesProvider).report(oldKey);
      await until(() async {
        final r = await row();
        return r.coverScanVersion == 0 || r.coverKey == newKey;
      });
      await pumpEventQueue(times: 50);

      expect((await row()).coverKey, oldKey);
      expect(f.fetched, isEmpty);

      // Next regular sync still respects the pause flag.
      await controller.trigger(uid);
      expect(controller.status(uid).phase, SyncPhase.enrichPaused);
      expect((await row()).coverKey, oldKey);
      expect(f.fetched, isEmpty);

      // Explicitly resuming recovers the evicted cover.
      await controller.resumeEnrich(uid);
      expect((await row()).coverKey, newKey);
      expect((await row()).coverScanVersion, cloudCoverVersion);
    },
  );
  test(
    'cover eviction miss resets saved remote WebDAV cover without running enrichment outside controller queue',
    () async {
      const remoteKey = 'ff/0123456789abcdef0123456789abcdef';
      final remoteUid = await f.add('webdav', 'https://remote-only.example/dav');
      final remoteSource = (await (f.db.select(
        f.db.sources,
      )..where((s) => s.uid.equals(remoteUid))).getSingle()).id;
      final trackId = await addTrack(
        f.db,
        remoteSource,
        locator: 'remote/song.mp3',
        status: TrackStatus.remote,
      );
      await f.db.customStatement(
        'UPDATE tracks SET in_library=1, tags_version=?, cover_key=?, cover_scan_version=? WHERE id=?',
        [cloudTagsVersion, remoteKey, cloudCoverVersion, trackId],
      );

      var remoteFetches = 0;
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
          cloudServicesProvider.overrideWithValue((
            factory: (kind, address, user, {password, storedAuth}) => f,
            decode: (locator, _) async => TagRead(path: locator),
            saveCover: (_) async {
              remoteFetches++;
              return '11/0123456789abcdef0123456789abcdef';
            },
            metered: () => false,
          )),
        ],
      );
      addTearDown(container.dispose);
      container.read(cloudSyncProvider);

      container.read(coverMissesProvider).report(remoteKey);
      await until(() async {
        final t = await (f.db.select(
          f.db.tracks,
        )..where((r) => r.id.equals(trackId))).getSingle();
        return t.coverScanVersion == 0 || remoteFetches > 0;
      });
      await pumpEventQueue(times: 50);

      final after = await (f.db.select(
        f.db.tracks,
      )..where((r) => r.id.equals(trackId))).getSingle();
      expect(remoteFetches, 0);
      expect(after.coverScanVersion, 0);
      expect(after.coverKey, remoteKey);
    },
  );
}

class _ColorMaker implements CoverMaker {
  const _ColorMaker({required this.key, required this.colors});
  final String key;
  final media.CoverColors colors;

  @override
  Future<List<CoverRead>> extract({
    required String cacheDir,
    required List<({int trackId, String path})> items,
    required bool sidecars,
  }) async => [
    for (final item in items)
      CoverRead(
        trackId: item.trackId,
        status: CoverStatus.found,
        key: key,
        made: true,
        colors: colors,
      ),
  ];

  @override
  Future<List<CoverColorsRead>> colorsFor({
    required String cacheDir,
    required List<String> keys,
  }) async => const [];
}
