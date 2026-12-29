import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_import.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecar_cover_import.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../support/async_settle.dart';
import '../../support/fake_cover_importer.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../../support/test_cloud_connections.dart';
import 'fixture.dart';

/// A source that holds a small picture of a file.
class _Thumbs extends _Files implements ThumbnailProvider {}

/// One whose files can be read in parts, and are never answered.
class _Ranged extends _Thumbs implements RangeReadProvider {
  final reads = <String>[];

  @override
  Future<ScanCapabilities> capabilities(
    CancelToken cancel, {
    ScanCapabilities? stored,
  }) async => caps;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    reads.add(locator);
    return const Err(SourceError(SourceErrorKind.unreachable));
  }
}

/// Records every `fetchCover`. On its own it is a source like WebDAV, whose
/// `fetchCover` of a song reads the whole file.
class _Files extends Fixture {
  final asked = <String>[];
  Uint8List? picture = Uint8List.fromList([1, 2, 3]);
  SourceError? error;

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    SourcePriority priority = SourcePriority.interactive,
    required CancelToken cancel,
  }) async {
    asked.add(locator);
    if (error case final error?) return Err(error);
    return Ok(picture);
  }
}

void main() {
  late _Files f;
  late String uid;
  late ProviderContainer container;

  Future<Track> row() => f.db.select(f.db.tracks).getSingle();

  CloudSongItem item([String locator = 'song.mp3', bool listedCover = true]) =>
      CloudSongItem(
        accountUid: uid,
        locator: locator,
        relPath: locator,
        sidecarsListed: true,
        listedCover: listedCover,
      );

  Future<void> start(_Files source) async {
    f = source;
    addTearDown(f.db.close);
    uid = await f.add();
    final dir = await Directory.systemTemp.createTemp('listed-cover-test-');
    addTearDown(() => dir.delete(recursive: true));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        cloudSidecarCoverImportProvider.overrideWithValue(
          CloudSidecarCoverImport(
            f.db,
            dir.path,
            importer: FakeCoverImporter(),
          ),
        ),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections((_, _) => f),
          decode: (_, _) => throw UnsupportedError('unused'),
          saveCover: (_) async => '',
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
  }

  setUp(() => start(_Thumbs()));

  Future<TrackId> browse() async =>
      (await container.read(browseTrackWriterProvider).ensureTrack(uid, [
        item(),
      ])).single;

  Future<void> play(TrackId id, int loadId) async {
    await container.read(cloudAccountSessionsProvider).ready;
    container.read(cloudPlayTouchProvider).onOpenedPlaying((
      entryId: 1,
      trackId: id,
      loadId: loadId,
    ));
    await pumpEventQueue();
  }

  Future<void> markRead() => f.db.customStatement(
    'UPDATE tracks SET tags_version=?, cover_scan_version=?',
    [cloudTagsVersion, cloudCoverVersion],
  );

  /// Songs of a Library folder that were read and hold no picture, as every
  /// such song was before the source was asked.
  Future<void> readSong([int count = 1]) async {
    await f.repo.addLibraryFolder(uid, '');
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [
      for (var i = 0; i < count; i++)
        RemoteEntry(
          locator: i == 0 ? 'song.mp3' : 'song$i.mp3',
          name: i == 0 ? 'song.mp3' : 'song$i.mp3',
        ),
    ];
    final source = await f.db.select(f.db.sources).getSingle();
    await ListingRunner(f.db, f).run(source.uid, CancelToken());
    await markRead();
  }

  Future<void> coverPass() async {
    final source = await f.db.select(f.db.sources).getSingle();
    await container
        .read(cloudSidecarCoverImportProvider)
        .loadMissingListed(source.id, f as _Thumbs, CancelToken());
  }

  Future<void> sync() async {
    final controller = container.read(cloudSyncProvider);
    await controller.trigger(uid);
    await controller.whenIdle(uid);
  }

  test('a read song without a picture is asked once', () async {
    await readSong();
    await sync();
    await sync();
    expect(f.asked, ['song.mp3']);
    expect((await row()).coverKey, isNotNull);
    expect((await row()).coverScanVersion, cloudThumbnailAsked);
  });

  test('"no picture" found by the pass is remembered', () async {
    f.picture = null;
    await readSong();
    await sync();
    await sync();
    expect(f.asked, ['song.mp3']);
    expect((await row()).coverKey, isNull);
  });

  test('a rate limit ends the pass at the first song', () async {
    await readSong(3);
    f.error = const SourceError(SourceErrorKind.rateLimited);
    await coverPass();
    expect(f.asked, hasLength(1));
  });

  test('a fault of the server is not taken for "no picture"', () async {
    await readSong();
    f.error = const SourceError(SourceErrorKind.unreachable, statusCode: 503);
    await coverPass();
    expect((await row()).coverScanVersion, cloudCoverVersion);
    f.error = null;
    await coverPass();
    expect(f.asked, ['song.mp3', 'song.mp3']);
    expect((await row()).coverKey, isNotNull);
  });

  test('one pass asks for a bounded number of songs', () async {
    f.picture = null;
    await readSong(maxListedCoversPerPass + 1);
    await coverPass();
    expect(f.asked, hasLength(maxListedCoversPerPass));
    await coverPass();
    expect(f.asked, hasLength(maxListedCoversPerPass + 1));
  });

  test('playing a song with only the small picture reads its file', () async {
    final ranged = _Ranged();
    await start(ranged);
    await readSong();
    await f.db.customStatement(
      'UPDATE tracks SET size_bytes=250000, cover_scan_version=?',
      [cloudCoverDeferred],
    );
    await play(TrackId((await row()).id), 1);
    await until(() => ranged.reads.isNotEmpty, what: 'a read of the file');
    expect(ranged.reads.first, 'song.mp3');
  });

  test('a rate limit ends the covers of a browse', () async {
    f.error = const SourceError(SourceErrorKind.rateLimited);
    await container.read(browseTrackWriterProvider).ensureTrack(uid, [
      for (var i = 0; i < maxBrowseEnsureCoverImports; i++) item('song$i.mp3'),
    ]);
    await until(() => f.asked.isNotEmpty);
    await pumpEventQueue(times: 200);
    // At most the requests already on the way, one for each of the 4 workers.
    expect(f.asked.length, lessThanOrEqualTo(4));
  });

  test('a saved song of an account with no folder gets a picture', () async {
    await container.read(browseTrackWriterProvider).ensureTrack(uid, [
      item('song.mp3', false),
    ]);
    await f.db.customStatement('UPDATE tracks SET in_library=1');
    await markRead();
    await sync();
    expect((await row()).coverKey, isNotNull);
    expect(
      container.read(cloudSyncProvider).status(uid).phase,
      SyncPhase.noLibraryFolders,
    );
  });

  test('a small picture is stored together with its mark', () async {
    await container.read(browseTrackWriterProvider).ensureTrack(uid, [
      item('song.mp3', false),
    ]);
    final dir = await Directory.systemTemp.createTemp('listed-cover-out-');
    addTearDown(() => dir.delete(recursive: true));
    await importCloudCoverBytes(
      db: f.db,
      outDir: dir.path,
      importer: FakeCoverImporter(),
      tempPrefix: 'listed-cover-',
      bytes: f.picture!,
      sourceId: (await row()).sourceId,
      locator: 'song.mp3',
      cancel: CancelToken(),
    );
    expect((await row()).coverKey, isNotNull);
    // A cover pass that runs next keeps a picture only when it sees this.
    expect((await row()).coverScanVersion, cloudThumbnailBeforePass);
  });

  test('a song read before the last tag version is asked too', () async {
    await readSong();
    await f.db.customStatement(
      'UPDATE tracks SET tags_version=5, bitrate=NULL',
    );
    await coverPass();
    expect(f.asked, ['song.mp3']);
  });

  test('a read song that has a picture is not asked', () async {
    await readSong();
    await f.db.customStatement("UPDATE tracks SET cover_key='from-file'");
    await sync();
    expect(f.asked, isEmpty);
    expect((await row()).coverKey, 'from-file');
  });

  test('a rate limit leaves the song for the next pass', () async {
    await readSong();
    f.error = const SourceError(SourceErrorKind.rateLimited);
    await sync();
    expect(container.read(cloudSyncProvider).status(uid).error, isNull);
    expect((await row()).coverScanVersion, cloudCoverVersion);
    f.error = null;
    await sync();
    expect((await row()).coverKey, isNotNull);
  });

  test('a source without small pictures is never asked about a song', () async {
    await start(_Files());
    await readSong();
    await sync();
    final id = await container.read(browseTrackWriterProvider).ensureTrack(
      uid,
      [
        CloudSongItem(
          accountUid: uid,
          locator: 'song.mp3',
          relPath: 'song.mp3',
          sidecarsListed: true,
        ),
      ],
    );
    await play(id.single, 1);
    expect(f.asked, isEmpty);
  });

  test('a played browsed song gets the small picture, asked once', () async {
    final id = await browse();
    await play(id, 1);
    await until(() async => (await row()).coverKey != null);
    await play(id, 2);
    await browse();
    await pumpEventQueue();
    expect(f.asked, ['song.mp3']);
    // The pass over the file is still due, so a picture in it can win.
    expect((await row()).coverScanVersion, cloudThumbnailBeforePass);
  });

  test('"no picture" is remembered', () async {
    f.picture = null;
    final id = await browse();
    await until(
      () async => (await row()).coverScanVersion == cloudThumbnailBeforePass,
    );
    await play(id, 1);
    await browse();
    await pumpEventQueue();
    expect(f.asked, ['song.mp3']);
    expect((await row()).coverKey, isNull);
  });

  test('a queued song is asked when its turn to play comes', () async {
    f.error = const SourceError(SourceErrorKind.rateLimited);
    final id = await browse();
    await until(() => f.asked.length == 1);
    await pumpEventQueue();
    f.error = null;
    await play(id, 1);
    await until(() async => (await row()).coverKey != null);
    expect(f.asked, ['song.mp3', 'song.mp3']);
  });
}
