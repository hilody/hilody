import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecar_cover_import.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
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
class _Thumbs extends Fixture implements ThumbnailProvider {
  final asked = <String>[];
  Uint8List? picture = Uint8List.fromList([1, 2, 3]);
  SourceError? error;

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async {
    asked.add(locator);
    if (error case final error?) return Err(error);
    return Ok(picture);
  }
}

void main() {
  late _Thumbs f;
  late String uid;
  late ProviderContainer container;

  Future<Track> row() => f.db.select(f.db.tracks).getSingle();

  CloudSongItem item() => CloudSongItem(
    accountUid: uid,
    locator: 'song.mp3',
    relPath: 'song.mp3',
    sidecarsListed: true,
    listedCover: true,
  );

  setUp(() async {
    f = _Thumbs();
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
  });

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
