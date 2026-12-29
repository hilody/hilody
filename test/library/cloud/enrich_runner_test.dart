import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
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
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_subsonic/testing.dart';
import 'package:hilody_subsonic/testing.dart' as subsonic_server;
import 'package:logging/logging.dart';

import '../../database/support/test_db.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import 'fixture.dart';
import '../../support/test_cloud_connections.dart';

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
          'down': const SourceError(
            SourceErrorKind.unreachable,
            statusCode: 503,
          ),
        };
        if (cover) f.errors.addAll(errors);
        f.files['']!.addAll([
          for (final name in ['gone', 'bad', 'down', 'good'])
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
    await f.db.customStatement(
      "UPDATE tracks SET cover_scan_version=0 WHERE cover_key='cover1'",
    );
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

    final scheduledWebDav = <String>[];
    final recoveredSubsonic = <(int, String, String)>[];

    await recoverEvictedCloudCovers(
      f.db,
      [davPresentKey, davRemoteKey, subsonicKey, 'not-a-valid-key'],
      cancel: CancelToken(),
      traitsOf: testTraitsOf,
      scheduleReread: scheduledWebDav.add,
      fetchStoredCover: (sourceId, accountUid, ref, _) async {
        recoveredSubsonic.add((sourceId, accountUid, ref));
      },
    );

    expect(scheduledWebDav, unorderedEquals([uid, 'dav-remote-only']));
    expect(recoveredSubsonic, [(subSource, 'sub-account', 'al-42')]);

    final updated = {
      for (final t in await f.db.select(f.db.tracks).get()) t.id: t,
    };
    expect(updated[presentTrack.id]!.coverScanVersion, 0);
    expect(updated[davRemoteTrack]!.coverScanVersion, 0);
    expect(updated[subTrack]!.coverScanVersion, 0);
  });
  const lost = 'aa/0123456789abcdef0123456789abcdef';

  /// An account of [kind] with a present and a saved song under the lost key.
  Future<List<int>> lostCovers(String kind) async {
    final source = await addSource(f.db, kind: kind, uid: kind);
    final ids = [
      for (final status in [TrackStatus.present, TrackStatus.remote])
        await addTrack(f.db, source, locator: status, status: status),
    ];
    for (final id in ids) {
      await f.db.customStatement(
        'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? '
        'WHERE id=?',
        [lost, cloudCoverVersion, id],
      );
      await upsertTrackDetails(
        f.db,
        TrackDetailsCompanion(trackId: Value(id), coverSrc: Value('$kind-ref')),
      );
    }
    return ids;
  }

  Future<int> scanVersion(int id) async => (await (f.db.select(
    f.db.tracks,
  )..where((t) => t.id.equals(id))).getSingle()).coverScanVersion;

  test('lost covers of a kind without a source stay as they are', () async {
    final ids = await lostCovers('gone');
    await f.db.customStatement('UPDATE sources SET deleted_at=1 WHERE uid=?', [
      uid,
    ]);
    final calls = <String>[];
    await recoverEvictedCloudCovers(
      f.db,
      [lost],
      cancel: CancelToken(),
      traitsOf: testTraitsOf,
      scheduleReread: calls.add,
      fetchStoredCover: (_, uid, _, _) async => calls.add(uid),
    );
    expect(calls, isEmpty);
    for (final id in ids) {
      expect(await scanVersion(id), cloudCoverVersion);
    }
  });
  test('lost covers follow what the source of a kind can do', () async {
    final scanned = await lostCovers('third-scans');
    final saved = (await lostCovers('third-asks')).last;
    final scheduled = <String>[];
    final asked = <(String, String)>[];
    await recoverEvictedCloudCovers(
      f.db,
      [lost],
      cancel: CancelToken(),
      traitsOf: (kind) => CloudSourceTraits(
        browseView: CloudBrowseView.folder,
        savesCollections: false,
        scansIntoLibrary: kind == 'third-scans',
        hasFileNames: false,
        refreshesSongs: false,
        loginInKeyring: false,
        songsDirectlyInFolder: false,
      ),
      scheduleReread: scheduled.add,
      fetchStoredCover: (_, uid, ref, _) async => asked.add((uid, ref)),
    );
    expect(scheduled, ['third-scans']);
    expect(asked, [('third-asks', 'third-asks-ref')]);
    for (final id in [...scanned, saved]) {
      expect(await scanVersion(id), 0);
    }
  });
  test('cloudSyncProvider reacts to coverMissesProvider and recovers evicted WebDAV cover via controller', () async {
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
          connections: testCloudConnections((kind, request) => f),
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
    await until(() async => (await row()).coverKey == newKey);
    expect((await row()).coverScanVersion, cloudCoverVersion);
  });
  test('one failed Subsonic recovery cancelling its child token does not stop other jobs or later miss batches', () async {
    const keyA = 'a1/0123456789abcdef0123456789abcdef';
    const keyB = 'b2/0123456789abcdef0123456789abcdef';
    const keyC = 'c3/0123456789abcdef0123456789abcdef';

    final uidA = await f.add('subsonic', 'https://fail-a.example');
    final uidB = await f.add('subsonic', 'https://ok-b.example');
    final srcA = (await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uidA))).getSingle()).id;
    final srcB = (await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uidB))).getSingle()).id;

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

    await seedSub(srcA, 'sub-a', keyA, 'ref-a');
    await seedSub(srcB, 'sub-b', keyB, 'ref-b');
    final trackC = await seedSub(srcB, 'sub-c', keyC, 'ref-c');

    final disposeCancel = CancelToken();
    final seenTokens = <(String, String, bool)>[];

    // First batch: job A cancels its child token and throws; job B must still
    // receive a fresh uncancelled child token.
    await recoverEvictedCloudCovers(
      f.db,
      [keyA, keyB],
      cancel: disposeCancel,
      traitsOf: testTraitsOf,
      fetchStoredCover: (_, accountUid, ref, jobCancel) async {
        seenTokens.add((accountUid, ref, jobCancel.isCancelled));
        if (accountUid == uidA) {
          jobCancel.cancel();
          throw const SourceError(SourceErrorKind.offline);
        }
      },
    );

    expect(disposeCancel.isCancelled, isFalse);
    expect(disposeCancel.listenerCount, 0);
    expect(
      seenTokens,
      unorderedEquals([(uidA, 'ref-a', false), (uidB, 'ref-b', false)]),
    );

    // Second miss batch with the same parent token must still run.
    final secondBatch = <(String, String, bool)>[];
    await recoverEvictedCloudCovers(
      f.db,
      [keyC],
      cancel: disposeCancel,
      traitsOf: testTraitsOf,
      fetchStoredCover: (_, accountUid, ref, jobCancel) async {
        secondBatch.add((accountUid, ref, jobCancel.isCancelled));
      },
    );
    expect(secondBatch, [(uidB, 'ref-c', false)]);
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
      traitsOf: testTraitsOf,
      fetchStoredCover: (_, _, _, jobCancel) async {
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
  });
  test('cloudSyncProvider recovers another Subsonic account and later miss batch after one failure', () async {
    const keyFail = 'd4/0123456789abcdef0123456789abcdef';
    const keyOk = 'e5/0123456789abcdef0123456789abcdef';
    const keyBatch2 = 'f6/0123456789abcdef0123456789abcdef';
    final cacheDir = await Directory.systemTemp.createTemp('sub-redo-');
    addTearDown(() => cacheDir.delete(recursive: true));

    final subCalls = <String>[];
    final failServer = subsonic_server.Server(addTearDown);
    await failServer.start((r) {
      subCalls.add('fail:${r.uri.queryParameters['id']}');
      r.response.statusCode = 500;
    });
    final okServer = subsonic_server.Server(addTearDown);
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
          connections: testCloudConnections((kind, request) {
            if (kind == SourceKind.subsonic) {
              return Uri.parse(request.root!).host == 'sub-fail.example'
                  ? SubsonicProvider(failServer.client)
                  : SubsonicProvider(okServer.client);
            }
            return f;
          }),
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
  });
  test('EnrichRunner without runLibraryPasses does not regroup local albums', () async {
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
  });
  test('cover eviction miss does not clear user pause even when status moved away from enrichPaused', () async {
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
          connections: testCloudConnections((kind, request) => f),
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
    await controller.whenIdle();

    // requestEnrich returns early while paused without overwriting failed phase.
    expect(controller.status(uid).phase, SyncPhase.failed);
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
  });
  test('cover eviction miss recovers saved remote WebDAV cover inside controller queue and honours metered wait', () async {
    const remoteKey = 'ff/0123456789abcdef0123456789abcdef';
    const recoveredKey = '11/0123456789abcdef0123456789abcdef';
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

    var metered = false;
    var remoteFetches = 0;
    final container = ProviderContainer(
      overrides: [
        mobileDataDeviceProvider.overrideWithValue(true),
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections((kind, request) => f),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async {
            remoteFetches++;
            return recoveredKey;
          },
          metered: () => metered,
        )),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(cloudSyncProvider);
    await controller.whenIdle();

    // Hold the per-account queue via exclusive(): recovery must wait behind it.
    final holdEntered = Completer<void>();
    final holdRelease = Completer<void>();
    final held = controller.exclusive(remoteUid, () async {
      holdEntered.complete();
      await holdRelease.future;
    });
    await holdEntered.future;

    container.read(coverMissesProvider).report(remoteKey);
    await until(() async {
      final t = await (f.db.select(
        f.db.tracks,
      )..where((r) => r.id.equals(trackId))).getSingle();
      return t.coverScanVersion == 0;
    });
    await pumpEventQueue(times: 50);
    expect(remoteFetches, 0);

    // Releasing the queue lets the queued enrich recover the saved remote cover.
    holdRelease.complete();
    await held;
    await until(() async {
      final t = await (f.db.select(
        f.db.tracks,
      )..where((r) => r.id.equals(trackId))).getSingle();
      return t.coverKey == recoveredKey;
    });
    expect(remoteFetches, 1);

    // On metered network, eviction queues a Wi-Fi wait and resumes when unmetered.
    metered = true;
    container.read(coverMissesProvider).report(recoveredKey);
    await until(
      () async =>
          controller.status(remoteUid).phase == SyncPhase.waitingUnmetered,
    );
    expect(remoteFetches, 1);
    metered = false;
    controller.resumeWaiting();
    await until(() async => remoteFetches == 2);
    final after = await (f.db.select(
      f.db.tracks,
    )..where((r) => r.id.equals(trackId))).getSingle();
    expect(after.coverScanVersion, cloudCoverVersion);
  });
  test(
    'a network that comes back syncs at once, within the metered rule',
    () async {
      // Its tags are read already: the fake cannot serve the file.
      await f.db.customStatement(
        'UPDATE tracks SET tags_version=?, cover_scan_version=?',
        [cloudTagsVersion, cloudCoverVersion],
      );
      var metered = false;
      final cost = ScriptedCost(sync: true);
      final container = ProviderContainer(
        overrides: [
          mobileDataDeviceProvider.overrideWithValue(true),
          appDatabaseProvider.overrideWithValue(f.db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          networkCostProvider.overrideWithValue(cost),
          cloudServicesProvider.overrideWithValue((
            connections: testCloudConnections((kind, request) => f),
            decode: (locator, _) async => TagRead(path: locator),
            saveCover: (_) async => 'unused',
            metered: () => metered,
          )),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(cloudSyncProvider);
      await until(() async => controller.status(uid).lastSyncAt != null);
      // Subsonic is not scanned: only the network coming back clears it.
      final unscanned = await f.add('subsonic', 'https://sub.example');

      for (final (level, expected) in [
        (NetworkCostLevel.unmetered, SyncPhase.idle),
        (NetworkCostLevel.metered, SyncPhase.waitingUnmetered),
      ]) {
        await controller.whenIdle();
        cost.emit(NetworkCostLevel.offline);
        for (final id in [uid, unscanned]) {
          controller.reportError(
            id,
            const SourceError(SourceErrorKind.offline),
          );
        }
        metered = level == NetworkCostLevel.metered;
        cost.emit(level);
        await until(
          () => controller.status(uid).phase == expected,
          what: '$level: $expected',
        );
        expect(controller.status(unscanned).phase, SyncPhase.idle);
      }
    },
  );
  test('evicted cover of a saved remote WebDAV song recovers on regular sync while a paused account skips it', () async {
    const oldKey = 'aa/11111111111111111111111111111111';
    const newKey = 'bb/22222222222222222222222222222222';
    final remoteUid = await f.add('webdav', 'https://saved-remote.example/dav');
    final remoteSource = (await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(remoteUid))).getSingle()).id;
    final trackId = await addTrack(
      f.db,
      remoteSource,
      locator: 'remote/album/song.flac',
      status: TrackStatus.remote,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, tags_version=?, cover_key=?, cover_scan_version=0 WHERE id=?',
      [cloudTagsVersion, oldKey, trackId],
    );

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections((kind, request) => f),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => newKey,
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(cloudSyncProvider);
    await controller.whenIdle();

    // Pause first and re-reset version so regular sync skips recovery.
    await controller.pauseEnrich(remoteUid);
    await f.db.customStatement(
      'UPDATE tracks SET cover_key=?, cover_scan_version=0 WHERE id=?',
      [oldKey, trackId],
    );
    f.fetched.clear();
    await controller.trigger(remoteUid);
    expect(controller.status(remoteUid).phase, SyncPhase.enrichPaused);
    expect(f.fetched, isEmpty);
    var rowAfterPause = await (f.db.select(
      f.db.tracks,
    )..where((r) => r.id.equals(trackId))).getSingle();
    expect(rowAfterPause.coverKey, oldKey);
    expect(rowAfterPause.coverScanVersion, 0);

    // Unpause via resumeEnrich, then reset again and verify regular trigger recovers it.
    await controller.resumeEnrich(remoteUid);
    var rowAfterResume = await (f.db.select(
      f.db.tracks,
    )..where((r) => r.id.equals(trackId))).getSingle();
    expect(rowAfterResume.coverKey, newKey);
    expect(rowAfterResume.coverScanVersion, cloudCoverVersion);

    await f.db.customStatement(
      'UPDATE tracks SET cover_key=?, cover_scan_version=0 WHERE id=?',
      [oldKey, trackId],
    );
    await controller.trigger(remoteUid);
    final recovered = await (f.db.select(
      f.db.tracks,
    )..where((r) => r.id.equals(trackId))).getSingle();
    expect(recovered.coverKey, newKey);
    expect(recovered.coverScanVersion, cloudCoverVersion);
  });
  test('EnrichRunner logs and survives Exception in runLibraryPasses while rethrowing Errors', () async {
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);

    final excRunner = EnrichRunner(
      f.db,
      (track, _) async => TagRead(
        path: track.locator,
        fields: const TagFields(
          title: 'Tagged',
          artists: ['Artist'],
          album: 'Broken Pass',
        ),
      ),
      runLibraryPasses: (_) async {
        throw const FileSystemException('disk full');
      },
    );
    expect(await excRunner.run(uid, CancelToken()), 1);
    expect((await row()).title, 'Tagged');
    expect((await row()).tagsVersion, cloudTagsVersion);
    expect(
      logs.any(
        (r) =>
            r.level == Level.WARNING &&
            r.message.contains('FileSystemException'),
      ),
      isTrue,
    );

    // Reset tags_version and verify programming Errors still propagate.
    await f.db.customStatement('UPDATE tracks SET tags_version=0');
    final errRunner = EnrichRunner(
      f.db,
      (track, _) async => TagRead(
        path: track.locator,
        fields: const TagFields(
          title: 'Tagged Again',
          artists: ['Artist'],
          album: 'Broken Pass',
        ),
      ),
      runLibraryPasses: (_) async => throw StateError('grouping bug'),
    );
    await expectLater(
      errRunner.run(uid, CancelToken()),
      throwsA(isA<StateError>()),
    );
  });
  test('cloudSyncProvider skips Subsonic cover recovery while account is needsLogin and resumes after clearAuthFailed', () async {
    const subKey = 'ab/0123456789abcdef0123456789abcdef';
    const subKeyAfter = 'bc/0123456789abcdef0123456789abcdef';
    final cacheDir = await Directory.systemTemp.createTemp('sub-login-');
    addTearDown(() => cacheDir.delete(recursive: true));

    final subCalls = <String>[];
    final server = subsonic_server.Server(addTearDown);
    await server.start((r) {
      subCalls.add(r.uri.queryParameters['id'] ?? '');
      r.response.statusCode = 200;
      r.response.headers.set('content-type', 'text/plain');
      r.response.write('not-an-image');
    });

    final subUid = await f.add('subsonic', 'https://sub-login.example');
    final subSrc = (await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(subUid))).getSingle()).id;
    Future<int> seedSub(String loc, String key, String ref) async {
      final id = await addTrack(
        f.db,
        subSrc,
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

    final subTrack = await seedSub('sub-1', subKey, 'ref-login');
    await seedSub('sub-2', subKeyAfter, 'ref-after-login');

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections(
            (kind, request) => kind == SourceKind.subsonic
                ? SubsonicProvider(server.client)
                : f,
          ),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => subKey,
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(cloudSyncProvider);
    controller.reportAuthFailed(subUid);
    expect(controller.status(subUid).phase, SyncPhase.needsLogin);

    container.read(coverMissesProvider).report(subKey);
    await until(() async {
      final t = await (f.db.select(
        f.db.tracks,
      )..where((r) => r.id.equals(subTrack))).getSingle();
      return t.coverScanVersion == 0;
    });
    await pumpEventQueue(times: 50);
    expect(subCalls, isEmpty);

    // Clearing auth block allows subsequent cover miss recovery.
    controller.clearAuthFailed(subUid);
    container.read(coverMissesProvider).report(subKeyAfter);
    await until(() async => subCalls.contains('ref-after-login'));
  });
  test('disposing cloudSyncProvider cancels an in-flight Subsonic cover recovery batch', () async {
    const subKey1 = 'cd/0123456789abcdef0123456789abcdef';
    const subKey2 = 'de/0123456789abcdef0123456789abcdef';
    final cacheDir = await Directory.systemTemp.createTemp('sub-disp-');
    addTearDown(() => cacheDir.delete(recursive: true));

    final logs = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(logs.add);
    addTearDown(logSub.cancel);

    final hitServer = Completer<void>();
    final release = Completer<void>();
    final seenRefs = <String>[];
    final httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final httpClient = SourceHttpClient();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      httpClient.close();
      await httpServer.close(force: true);
    });
    httpServer.listen((r) async {
      if (r.uri.path.endsWith('getCoverArt.view')) {
        seenRefs.add(r.uri.queryParameters['id'] ?? '');
        if (!hitServer.isCompleted) hitServer.complete();
        await release.future;
        try {
          r.response.statusCode = 200;
          r.response.headers.set('content-type', 'text/plain');
          r.response.write('late');
          await r.response.close();
        } catch (_) {}
      } else {
        subsonic_server.respond(r, data: {});
        await r.response.close();
      }
    });
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${httpServer.port}/music',
    ) as Ok<SourceAddress, SourceAddressError>).value;
    final subClient = SubsonicClient.login(httpClient, address, 'u', 'p');

    final subUid = await f.add('subsonic', 'https://sub-dispose.example');
    final subSrc = (await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(subUid))).getSingle()).id;
    Future<void> seedSub(String loc, String key, String ref) async {
      final id = await addTrack(
        f.db,
        subSrc,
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
    }

    await seedSub('sub-hang-1', subKey1, 'ref-hang-1');
    await seedSub('sub-hang-2', subKey2, 'ref-hang-2');

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections(
            (kind, request) =>
                kind == SourceKind.subsonic ? SubsonicProvider(subClient) : f,
          ),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => subKey1,
          metered: () => false,
        )),
      ],
    );
    container.read(cloudSyncProvider);
    container.read(coverMissesProvider).report(subKey1);
    container.read(coverMissesProvider).report(subKey2);
    await hitServer.future.timeout(const Duration(seconds: 5));

    // Disposing the container cancels batchCancel, immediately aborting the
    // hung HTTP request and preventing the next ref in the batch from starting.
    container.dispose();
    await until(
      () async => logs.any(
        (r) => r.message.contains('subsonic cover import failed (SourceError)'),
      ),
    );
    release.complete();
    await pumpEventQueue(times: 50);
    expect(seenRefs, hasLength(1));
  });
  test('cloudSyncProvider maintenance repairs legacy missing saved policy-excluded rows before GC on enrich-only sync', () async {
    final existing = await row();
    await f.db.customStatement(
      'UPDATE tracks SET tags_version=?, cover_scan_version=? WHERE id=?',
      [cloudTagsVersion, cloudCoverVersion, existing.id],
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections((kind, request) => f),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => 'aa/0123456789abcdef0123456789abcdef',
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(cloudSyncProvider);
    await controller.whenIdle();

    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final savedMp4 = await addTrack(
      f.db,
      source.id,
      locator: 'legacy.mp4',
      status: TrackStatus.missing,
    );
    final unsavedMp4 = await addTrack(
      f.db,
      source.id,
      locator: 'unsaved.mp4',
      status: TrackStatus.missing,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, missing_since=1 WHERE id=?',
      [savedMp4],
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=0, missing_since=1 WHERE id=?',
      [unsavedMp4],
    );

    // Enrich-only sync skips listing and relies on maintenance() to repair before GC.
    await controller.resumeEnrich(uid);

    final byId = {
      for (final t in await f.db.select(f.db.tracks).get()) t.id: t,
    };
    expect(byId[savedMp4], isNotNull);
    expect(byId[savedMp4]!.status, TrackStatus.remote);
    expect(byId[savedMp4]!.inLibrary, 1);
    expect(byId[savedMp4]!.missingSince, isNull);
    expect(byId.containsKey(unsavedMp4), isFalse);
  });

  test('WebDAV skips healthy v5 rows and reads v0 rows', () async {
    expect(cloudTagsVersion, 6);
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final existing = await row();
    await f.db.customStatement(
      'UPDATE tracks SET tags_version=?, cover_scan_version=? WHERE id=?',
      [5, cloudCoverVersion, existing.id],
    );
    final v0Id = await addTrack(f.db, source.id, locator: 'needs-read.flac');
    await f.db.customStatement(
      'UPDATE tracks SET tags_version=0, cover_scan_version=? WHERE id=?',
      [cloudCoverVersion, v0Id],
    );

    final seen = <String>[];
    final runner = EnrichRunner(f.db, (track, _) async {
      seen.add(track.locator);
      return TagRead(
        path: track.locator,
        fields: const TagFields(title: 'Fresh'),
      );
    });
    expect(await runner.run(uid, CancelToken()), 1);
    expect(seen, ['needs-read.flac']);

    final rows = {
      for (final t in await f.db.select(f.db.tracks).get()) t.locator: t,
    };
    expect(rows[existing.locator]!.tagsVersion, 5);
    expect(rows['needs-read.flac']!.tagsVersion, cloudTagsVersion);
    expect(rows['needs-read.flac']!.title, 'Fresh');
  });

  test('a v5 MP3 with an impossible bitrate is read again once', () async {
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final broken = await row();
    final healthy = await addTrack(f.db, source.id, locator: 'ok.mp3');
    final other = await addTrack(f.db, source.id, locator: 'hi.flac');
    for (final (id, bitrate) in [
      (broken.id, 90000),
      (healthy, 330),
      (other, 900),
    ]) {
      await f.db.customStatement(
        'UPDATE tracks SET tags_version=5, bitrate=?, cover_scan_version=? '
        'WHERE id=?',
        [bitrate, cloudCoverVersion, id],
      );
    }
    final seen = <String>[];
    final runner = EnrichRunner(f.db, (track, _) async {
      seen.add(track.locator);
      // Still impossible after the read: the new version ends it.
      return TagRead(
        path: track.locator,
        fields: const TagFields(bitrate: 90000),
      );
    });
    await runner.run(uid, CancelToken());
    await runner.run(uid, CancelToken());
    expect(seen, ['song.mp3']);
  });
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
