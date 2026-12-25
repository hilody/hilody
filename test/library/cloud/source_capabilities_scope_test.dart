import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show cloudSubsonicRefreshOverride;
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/lyrics/state/lyrics_facts_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../../database/support/test_db.dart';
import '../../storage/subsonic/server.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

class _Importer implements CoverImporter {
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async => const CoverImportResult.done(key: 'key');
}

/// The app container under a [ProviderScope], with one account on a loopback
/// server: an unused provider is disposed in a microtask here.
class _App {
  _App(this.db, this.server, this.limiter, this.container, this.sourceId);
  final AppDatabase db;
  final Server server;
  final HostLimiter limiter;
  final ProviderContainer container;
  final int sourceId;

  List<String> get endpoints => [
    for (final r in server.requests) r.uri.pathSegments.last,
  ];
}

void _scoped(String name, String kind, Future<void> Function(_App app) body) {
  testWidgets(name, (tester) async {
    // Widget tests answer every request with 400.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await tester.runAsync(() async {
      final server = Server();
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add(Uint8List.fromList([137, 80, 78, 71]));
        } else {
          respond(
            r,
            data: {
              'song': {'id': 's1', 'title': 'Changed', 'artist': 'A'},
              'lyrics': {'value': 'la'},
            },
          );
        }
      });
      final dir = await Directory.systemTemp.createTemp('scope-');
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
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          subsonicCoverImportProvider.overrideWithValue(
            SubsonicCoverImport(db, dir.path, importer: _Importer()),
          ),
          cloudSubsonicRefreshOverride,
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
              root: Value('${server.address}'),
              configJson: const Value(
                '{"auth":{"mode":"password","p":"enc:70"}}',
              ),
              addedAt: 0,
              updatedAt: 0,
            ),
          );
      await addMount(db, id, root: '${server.address}');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox(),
        ),
      );
      await body(_App(db, server, limiter, container, id));
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await limiter.dispose();
      await db.close();
    });
  });
}

const _item = CloudSongItem(
  accountUid: 'uid',
  locator: 's1',
  relPath: '',
  revision: 'r',
  serverTags: CloudSongTags(title: 'T', coverRef: 'c1'),
);

void main() {
  _scoped('saving a Subsonic song imports its cover', SourceKind.subsonic, (
    app,
  ) async {
    await app.container.read(browseTrackWriterProvider).addToLibrary('uid', [
      _item,
    ]);
    await until(
      () async =>
          (await app.db.select(app.db.tracks).getSingle()).coverKey == 'key',
    );
    expect(app.endpoints, ['getCoverArt.view']);
  });

  _scoped('saving a WebDAV file asks the server nothing', SourceKind.webdav, (
    app,
  ) async {
    // A WebDAV item never carries a cover id.
    await app.container.read(browseTrackWriterProvider).addToLibrary('uid', [
      const CloudSongItem(
        accountUid: 'uid',
        locator: 'a.mp3',
        relPath: 'a.mp3',
        serverTags: CloudSongTags(title: 'Shown'),
      ),
    ]);
    expect((await app.db.select(app.db.tracks).getSingle()).tagsVersion, 0);
    await pumpEventQueue();
    expect(app.server.requests, isEmpty);
  });

  _scoped('song info refreshes a Subsonic song', SourceKind.subsonic, (
    app,
  ) async {
    final id = await addTrack(
      app.db,
      app.sourceId,
      locator: 's1',
      title: 'Old',
      status: TrackStatus.remote,
    );
    await app.db.customStatement('UPDATE tracks SET in_library = 1');
    final watch = app.container.listen(
      songDetailsProvider(TrackId(id)),
      (_, _) {},
    );
    await until(
      () async =>
          (await app.db.select(app.db.tracks).getSingle()).title == 'Changed',
    );
    expect(app.endpoints.where((e) => e == 'getSong.view'), hasLength(1));
    watch.close();
  });

  _scoped('the tag editor asks a WebDAV song', SourceKind.webdav, (app) async {
    final id = await addTrack(
      app.db,
      app.sourceId,
      locator: 'a.mp3',
      title: 'a',
    );
    await app.db.customStatement('UPDATE tracks SET in_library = 1');
    final data = await app.container.read(tagEditorStoreProvider).load([
      TrackId(id),
    ]);
    final song = data.songs.single;
    expect((song.hasFileName, song.unread), (true, true));
  });

  _scoped(
    'taking back a lost value asks a Subsonic song again',
    SourceKind.subsonic,
    (app) async {
      final id = await addTrack(
        app.db,
        app.sourceId,
        locator: 's1',
        status: TrackStatus.remote,
      );
      await app.db.customStatement(
        "UPDATE tracks SET in_library = 1, revision = 'r'",
      );
      final track = await app.db.select(app.db.tracks).getSingle();
      await upsertTrackEdit(
        app.db,
        trackUid: track.uid,
        edits: TrackEdits({TrackEditField.comment: 'Mine'}),
        sourceKind: TrackEditSourceKind.subsonic,
        now: 1,
      );
      await app.container.read(trackEditsServiceProvider).save([
        TrackEditOp(TrackId(id), unlock: {TrackEditField.comment}),
      ]);
      expect((await app.db.select(app.db.tracks).getSingle()).revision, isNull);
    },
  );

  _scoped('song details of a WebDAV song', SourceKind.webdav, (app) async {
    final id = await addTrack(app.db, app.sourceId, locator: 'a.mp3');
    for (final provider in [
      songDetailsProvider(TrackId(id)),
      songCardDetailsProvider(TrackId(id)),
    ]) {
      final watch = app.container.listen(provider, (_, _) {});
      final details = (await app.container.read(provider.future))!;
      expect((details.path, details.cloudTagsPending), ('a.mp3', true));
      watch.close();
    }
  });

  for (final (kind, status, expected) in [
    (SourceKind.subsonic, TrackStatus.present, 's1'),
    (SourceKind.webdav, TrackStatus.remote, 'a/b.lrc'),
  ]) {
    _scoped('lyrics facts of a $kind song', kind, (app) async {
      final id = await addTrack(
        app.db,
        app.sourceId,
        locator: kind == SourceKind.subsonic ? 's1' : 'a/b.mp3',
        status: status,
      );
      final provider = lyricsFactsProvider(TrackId(id));
      final watch = app.container.listen(provider, (_, _) {});
      final facts = (await app.container.read(provider.future))!;
      expect(facts.cloudItem?.locator, expected);
      watch.close();
    });
  }

  _scoped('lyrics of a Subsonic song are not a sidecar', SourceKind.subsonic, (
    app,
  ) async {
    await app.container.read(cloudAccountSessionsProvider).ready;
    final text = await app.container
        .read(cloudLyricsServiceProvider)
        .fetch('uid', 's1', cancel: CancelToken());
    expect((text?.text, text?.fromSidecar), ('la', false));
  });
}
