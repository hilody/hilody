import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_provider.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

Map<String, Object?> _streaming({required bool lyrics}) => streamingManifest(
  script: {
    'music.search': 'search.js',
    'music.stream': 'stream.js',
    if (lyrics) 'music.lyrics': 'lyrics.js',
  },
);

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = openTestDb();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(
          TestAppPaths.single(Directory.systemTemp),
        ),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> install(int n, Map<String, Object?> manifest) => container
      .read(pluginRowsProvider)
      .installOrRevive(
        testInstallId(n),
        draftOf(packageOf(manifest, {'src/stream.js': 'x'})),
        const PluginSource.file('demo.zip'),
      );

  /// An update of the stored plugin: its new manifest and a newer stamp (the
  /// parsed manifest is cached per stamp).
  Future<void> updateManifest(int n, Map<String, Object?> manifest) =>
      db.customUpdate(
        'UPDATE plugins SET manifest_json = ?, updated_at = updated_at + 1 '
        'WHERE install_id = ?',
        variables: [
          Variable.withString(jsonEncode(manifest)),
          Variable.withString(testInstallId(n)),
        ],
        updates: {db.plugins},
      );

  Future<Map<String, LyricsSource>> sources() async {
    container.listen(streamingLyricsSourcesProvider, (_, _) {});
    await pumpEventQueue();
    return container.read(streamingLyricsSourcesProvider);
  }

  test('only streaming installs that declare lyrics', () async {
    await install(1, _streaming(lyrics: true));
    await install(2, _streaming(lyrics: false));
    final found = await sources();
    expect(found.keys, [testInstallId(1)]);
    expect(found[testInstallId(1)]!.item, isNull);
    expect(found[testInstallId(1)]!.problem, isNull);
  });

  test('a lyrics plugin is not a streaming source', () async {
    await install(1, validManifest());
    expect(await sources(), isEmpty);
  });

  test('a plugin updated to add the script appears', () async {
    await install(1, _streaming(lyrics: false));
    expect(await sources(), isEmpty);
    await updateManifest(1, _streaming(lyrics: true));
    await pumpEventQueue();
    expect(container.read(streamingLyricsSourcesProvider).keys, [
      testInstallId(1),
    ]);
  });

  test('a manifest that no longer parses is absent', () async {
    await install(1, _streaming(lyrics: true));
    await db.customStatement(
      "UPDATE plugins SET manifest_json = '{oops' WHERE install_id = ?",
      [testInstallId(1)],
    );
    expect(await sources(), isEmpty);
  });

  group('playingSourceProvider', () {
    Future<TrackId> remoteTrack(String root, String locator) async {
      final source = await addSource(db, kind: SourceKind.plugin, root: root);
      return TrackId(
        await addTrack(
          db,
          source,
          locator: locator,
          status: TrackStatus.remote,
        ),
      );
    }

    Future<LyricsSource?> playing(TrackId id) async {
      container.listen(playingSourceProvider(id), (_, _) {});
      container.listen(streamingLyricsSourcesProvider, (_, _) {});
      await pumpEventQueue();
      return container.read(playingSourceProvider(id));
    }

    test('the track source with its item', () async {
      await install(1, _streaming(lyrics: true));
      final id = await remoteTrack(testInstallId(1), 'vid1');
      final source = await playing(id);
      expect(source!.id, testInstallId(1));
      expect(
        source.item,
        SourceItem(installId: testInstallId(1), account: null, itemId: 'vid1'),
      );
    });

    test('null for a local track', () async {
      final local = await addSource(db);
      final id = TrackId(await addTrack(db, local, locator: 'a.flac'));
      expect(await playing(id), isNull);
    });

    test('null without a lyrics script, and for a removed plugin', () async {
      await install(1, _streaming(lyrics: false));
      final noScript = await remoteTrack(testInstallId(1), 'v');
      expect(await playing(noScript), isNull);
      final gone = await remoteTrack(testInstallId(7), 'v');
      expect(await playing(gone), isNull);
    });

    test('a plugin that gains the script is picked up', () async {
      await install(1, _streaming(lyrics: false));
      final id = await remoteTrack(testInstallId(1), 'v');
      expect(await playing(id), isNull);
      await updateManifest(1, _streaming(lyrics: true));
      await pumpEventQueue();
      expect(container.read(playingSourceProvider(id)), isNotNull);
    });
  });
}
