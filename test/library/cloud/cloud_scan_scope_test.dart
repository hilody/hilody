import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/browse/folder_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show cloudServicesOverride;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_holder.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_webdav/testing.dart' show item, multi;

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

class _Cost extends NetworkCostHolder {
  @override
  Future<void> stopWatching() async {}
}

/// The app container under a [ProviderScope], with one account on a loopback
/// server: an unused provider is disposed in a microtask here.
class _App {
  _App(this.db, this.container, this.sourceId);
  final AppDatabase db;
  final ProviderContainer container;
  final int sourceId;
}

void _scoped(
  String name,
  String kind, {
  required String auth,
  required Future<void> Function(HttpRequest) handle,
  Future<void> Function(AppDatabase db, int sourceId)? seed,
  required Future<void> Function(_App app) body,
}) {
  testWidgets(name, (tester) async {
    // Widget tests answer every request with 400.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(handle);
      final root = 'http://127.0.0.1:${server.port}/dav';
      final dir = await Directory.systemTemp.createTemp('scan-scope-');
      addTearDown(() => dir.delete(recursive: true));
      final db = openTestDb();
      final limiter = HostLimiter();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
          networkCostProvider.overrideWithValue(_Cost()),
          cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          cloudServicesOverride(
            limiter: limiter,
            metered: () => false,
            decode: (path, _) async => TagRead(path: path),
            saveCover: (_) async => 'cover',
          ),
        ],
      );
      final id = await db
          .into(db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: 'uid',
              kind: kind,
              name: 'server',
              account: const Value('u'),
              root: Value(root),
              configJson: Value('{"auth":$auth}'),
              addedAt: 0,
              updatedAt: 0,
            ),
          );
      await addMount(db, id, root: root);
      await seed?.call(db, id);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox(),
        ),
      );
      await body(_App(db, container, id));
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await limiter.dispose();
      await server.close(force: true);
      await db.close();
    });
  });
}

/// File name to etag and size.
typedef _Files = Map<String, (String, int)>;

/// A WebDAV folder. Range requests get the whole file, so no tag is read.
Future<void> Function(HttpRequest) _dav(_Files Function() files) => (r) async {
  if (r.method == 'PROPFIND') {
    final now = files();
    r.response.statusCode = 207;
    r.response.write(
      multi(
        item('', etag: now.values.map((f) => f.$1).join('-')) +
            [
              if (r.headers.value('depth') != '0')
                for (final MapEntry(:key, value: (etag, size)) in now.entries)
                  item(
                    key,
                    etag: etag,
                    extra: '<getcontentlength>$size</getcontentlength>',
                  ),
            ].join(),
      ),
    );
  } else {
    r.response.add(List.filled(16, 0));
  }
  await r.response.close();
};

Future<void> _wholeAccount(AppDatabase db, int id) async {
  await addRemoteLibraryFolder(db, id, '', '', 0);
}

const _lost = 'aa/0123456789abcdef0123456789abcdef';

/// A saved song whose cover file is gone.
Future<void> _savedSong(AppDatabase db, int sourceId) async {
  final id = await addTrack(
    db,
    sourceId,
    locator: 's1',
    status: TrackStatus.remote,
  );
  await db.customStatement(
    'UPDATE tracks SET in_library=1, cover_key=? WHERE id=?',
    [_lost, id],
  );
  await upsertTrackDetails(
    db,
    TrackDetailsCompanion(trackId: Value(id), coverSrc: const Value('al-1')),
  );
}

void main() {
  _Files files = {};
  setUp(() => files = {'a.mp3': ('a1', 11), 'b.mp3': ('b1', 22)});

  _scoped(
    'the schedule of the app scans a WebDAV account',
    SourceKind.webdav,
    auth: '{"password":"p"}',
    handle: _dav(() => files),
    seed: _wholeAccount,
    body: (app) async {
      Future<Map<String, Track>> songs() async => {
        for (final t in await app.db.select(app.db.tracks).get()) t.locator: t,
      };
      final sync = app.container.read(cloudSyncProvider);
      await sync.whenIdle();
      final first = await songs();
      expect(first.keys, unorderedEquals(['a.mp3', 'b.mp3']));
      expect(first.values.map((t) => t.status), everyElement('present'));
      final mount = await app.db.select(app.db.sourceMounts).getSingle();
      expect(mount.lastScanAt, isNotNull);
      final trees = app.container.listen(folderTreesProvider, (_, _) {});
      await until(
        () async => trees.read().value?.singleOrNull?.node.deepSongs == 2,
      );
      expect(trees.read().value!.single.source, isA<CloudFolderRoot>());
      trees.close();

      files = {'b.mp3': ('b2', 23), 'c.mp3': ('c1', 33)};
      await sync.scheduled();
      await sync.whenIdle();
      final second = await songs();
      expect(second['c.mp3']?.status, TrackStatus.present);
      expect(second['b.mp3']?.id, first['b.mp3']!.id);
      expect(second['b.mp3']?.revision, isNot(first['b.mp3']!.revision));
      expect(second['a.mp3']?.status, TrackStatus.missing);
    },
  );

  final asked = <String>[];
  _scoped(
    'a lost cover of a Subsonic song is asked for again',
    SourceKind.subsonic,
    auth: '{"mode":"password","p":"enc:70"}',
    handle: (r) async {
      asked.add('${r.uri.pathSegments.last} ${r.uri.queryParameters['id']}');
      r.response.headers.set('content-type', 'text/plain');
      r.response.write('not-an-image');
      await r.response.close();
    },
    seed: _savedSong,
    body: (app) async {
      final sync = app.container.read(cloudSyncProvider);
      await sync.whenIdle();
      app.container.read(coverMissesProvider).report(_lost);
      await until(() async => asked.isNotEmpty);
      await pumpEventQueue();
      expect(asked, ['getCoverArt.view al-1']);
    },
  );
}
