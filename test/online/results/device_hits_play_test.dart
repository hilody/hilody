import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecar_cover_import.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/browse/viewed_cloud_account.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/results/search_hit.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/results/play_hits.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../library/cloud/fixture.dart';
import '../../support/async_settle.dart';
import '../../support/cloud_account_search_support.dart';
import '../../support/cloud_kinds.dart';
import '../../support/fake_cover_importer.dart';
import '../../support/fake_playback_commands.dart';
import '../../support/memory_settings_store.dart';
import '../tracks/tracks_test_support.dart';

/// A source that holds a small picture of a file and counts who asks.
class _Thumbs extends Fixture implements ThumbnailProvider {
  final asked = <String>[];

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    SourcePriority priority = SourcePriority.interactive,
    required CancelToken cancel,
  }) async {
    asked.add(locator);
    return const Ok(null);
  }
}

void main() {
  late _Thumbs source;
  late ProviderContainer container;
  late String uid;

  setUp(() async {
    source = _Thumbs();
    addTearDown(source.db.close);
    uid = await source.add();
    final dir = await Directory.systemTemp.createTemp('device-hits-test-');
    addTearDown(() => dir.delete(recursive: true));
    final rows = PluginRows(source.db);
    container = ProviderContainer(
      overrides: [
        onlineTrackWriterProvider.overrideWithValue(
          OnlineTrackWriter(
            source.db,
            rows,
            configOf(source.db, rows),
            storageOf(source.db),
          ),
        ),
        appDatabaseProvider.overrideWithValue(source.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
        browseTrackWriterProvider.overrideWithValue(
          BrowseTrackWriter(
            source.db,
            sidecarCovers: CloudSidecarCoverImport(
              source.db,
              dir.path,
              importer: FakeCoverImporter(),
            ),
            providerFor: (_) => source,
            traitsOf: (kind) =>
                testCloudRegistry.cloudSource(kind)?.source.traits,
          ),
        ),
        // 'newer' is used later than the account of the song: it is viewed.
        ...cloudSearchOverrides(
          accounts: () => Stream.value([
            cloudAccount('newer', 'webdav'),
            cloudAccount(uid, 'webdav'),
          ]),
          adapter: (_) => null,
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(viewedCloudAccountUidProvider('webdav'), (_, _) {});
    await pumpEventQueue();
  });

  Future<OnlinePlayResult> play(bool listedCover) async {
    final result = await container.read(playHitsActionProvider).play([
      CloudSongHit(
        uid,
        CloudSongItem(
          accountUid: uid,
          locator: 'song.mp3',
          relPath: 'song.mp3',
          sidecarsListed: true,
          listedCover: listedCover,
        ),
      ),
    ], context: const PlayContext(PlayContextKind.queue, label: 'Search'));
    await pumpEventQueue();
    return result;
  }

  // The flag the hits of a device search carry is the only thing between
  // writing them and one request to their source for each.
  test(
    'writing a song asks its picture only when it says it has one',
    () async {
      expect(await play(false), OnlinePlayResult.played);
      expect(source.asked, isEmpty);
      await source.db.customStatement('DELETE FROM tracks');
      expect(await play(true), OnlinePlayResult.played);
      await until(() => source.asked.isNotEmpty);
      expect(source.asked, ['song.mp3']);
    },
  );

  test('playing from the search does not move the Cloud page', () async {
    expect(container.read(viewedCloudAccountUidProvider('webdav')), 'newer');
    await play(false);
    await container.read(cloudAccountPrefsProvider.notifier).touch(uid);
    await pumpEventQueue();
    expect(container.read(viewedCloudAccountUidProvider('webdav')), 'newer');
  });
}
