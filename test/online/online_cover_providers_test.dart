import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/data/scan/native_cover_maker.dart';
import 'package:kanaru/src/library/domain/scan/cover_read.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/online/data/cache/online_cover_colors.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/online/state/online_cover_providers.dart';

import '../database/support/test_db.dart';
import '../support/fake_cover_importer.dart';

void main() {
  test('the cache root is the dedicated covers folder of the cache', () {
    final dir = onlineCoversDirectory('/home/u/.cache/hilody');
    expect(dir.path, '/home/u/.cache/hilody/online-covers');
    expect(checkedOnlineCoversRoot(dir), same(dir));
    // A trailing separator still names the same folder.
    expect(
      () => checkedOnlineCoversRoot(Directory('/x/online-covers/')),
      returnsNormally,
    );
  });

  test('any other folder is refused, so no other covers can be wiped', () {
    for (final path in [
      '/home/u/.cache/hilody',
      '/home/u/.cache/hilody/covers',
      '/home/u/.cache/hilody/online-covers/g',
      '/',
      '',
    ]) {
      expect(
        () => checkedOnlineCoversRoot(Directory(path)),
        throwsArgumentError,
        reason: path,
      );
    }
  });

  test('disposing the app closes the cover cache it built', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final tmp = Directory.systemTemp.createTempSync('online_cover_wiring');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRowsProvider.overrideWithValue(PluginRows(db)),
        onlineStreamingLocksProvider.overrideWithValue(() async => {}),
        onlineCoversRootProvider.overrideWithValue(
          Directory('${tmp.path}/online-covers'),
        ),
        onlineCoverImporterProvider.overrideWithValue(FakeCoverImporter()),
      ],
    );
    final cache = container.read(onlineRemoteCoversProvider);
    expect(
      identical(cache, container.read(onlineRemoteCoversProvider)),
      isTrue,
    );
    container.dispose();
    // A closed cache ends its change stream and answers loads with none.
    expect(
      await cache.changes.toList().timeout(const Duration(seconds: 5)),
      isEmpty,
    );
    final load = cache.load(
      const RemoteCoverRef(
        installId: 'i',
        kind: RemoteCoverKind.track,
        itemId: 'a',
        url: 'https://cdn.example/a.jpg',
      ),
    );
    expect(await load.result, isA<RemoteCoverNone>());
  });

  test(
    'the colour source is built from the app database and the maker',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final tmp = Directory.systemTemp.createTempSync('online_colors_wiring');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRowsProvider.overrideWithValue(PluginRows(db)),
          onlineStreamingLocksProvider.overrideWithValue(() async => {}),
          onlineCoversRootProvider.overrideWithValue(
            Directory('${tmp.path}/online-covers'),
          ),
          onlineCoverImporterProvider.overrideWithValue(FakeCoverImporter()),
          onlineCoverMakerProvider.overrideWithValue(_NoMaker()),
        ],
      );
      addTearDown(container.dispose);
      final source = container.read(onlineRemoteCoverColorsProvider);
      expect(source, isA<OnlineCoverColors>());
      expect(
        identical(source, container.read(onlineRemoteCoverColorsProvider)),
        isTrue,
      );
      // No key: answers none without touching the maker.
      expect(
        await source.colorsOf(
          const RemoteCoverFiles(thumbPath: 't', fullPath: 'f'),
        ),
        isNull,
      );
    },
  );
}

class _NoMaker implements CoverMaker {
  @override
  Future<List<CoverColorsRead>> colorsFor({
    required String cacheDir,
    required List<String> keys,
  }) => throw StateError('not called');

  @override
  Future<List<CoverRead>> extract({
    required String cacheDir,
    required List<({int trackId, String path})> items,
    required bool sidecars,
  }) => throw StateError('not called');
}
