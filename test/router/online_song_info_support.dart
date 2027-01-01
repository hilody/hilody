import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/ui/menus/online_song_entry_impl.dart';
import 'package:hilody/src/online/data/run/ai_run_options.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../online/state/detail/detail_support.dart' show FakeDetailBrowse;
import '../online/tracks/tracks_test_support.dart'
    show repoSource, streamingWith;
import '../plugins/data/services_test_support.dart';
import '../plugins/data/store_test_support.dart';
import '../plugins/state/remote_sources_support.dart' show SwitchLicense;
import '../support/async_settle.dart';
import '../support/fake_document_picker.dart';
import '../library/ui/info/song_info_online_support.dart' show FakeLinkOpener;
import 'online_over_tabs_support.dart';

export '../plugins/state/remote_sources_support.dart' show fileSource;
export '../online/tracks/tracks_test_support.dart' show repoSource;

const songLink = 'https://music.audius.co/drake/jumpman';
const songTitle = 'Jumpman';
const songArtists = 'Drake & Future';
const songAlbum = 'What a Time to Be Alive';

const _withPages = {
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'music.artist': 'artist.js',
  'music.album': 'album.js',
};

/// The ids the plugin stored for [songTitle].
const _refs = CardRefs(
  artists: [
    RefEntry(id: 'a1', name: 'Drake'),
    RefEntry(id: 'a2', name: 'Future'),
  ],
  album: RefEntry(id: 'al1', name: songAlbum),
);

/// Songs that fill the list around [songTitle], so the list scrolls.
const _filler = [
  'Shape of You',
  'Blinding Lights',
  'Levitating',
  'Bad Guy',
  'Watermelon Sugar',
  'Dance Monkey',
  'Someone Like You',
  'Rolling in the Deep',
  'Uptown Funk',
  'Happier',
  'Perfect',
  'Thinking Out Loud',
  'As It Was',
  'Stay',
  'Heat Waves',
  'Peaches',
  'Good 4 U',
  'Save Your Tears',
  'Believer',
  'Havana',
  'Senorita',
  'Sunflower',
  'Circles',
  'Memories',
];

/// Fails the test when a plugin script is run.
class NoRunner extends Fake implements PluginRunner {
  var called = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    called = true;
    throw TestFailure('a plugin script was run');
  }
}

/// The real app over real plugin rows and real database rows: what a song
/// info opened from Favorites sees, with the port of the app.
class SongInfoApp {
  SongInfoApp._(
    this.tester,
    this.rig,
    this.fetcher,
    this.license,
    this.runner,
    this.opener,
  );

  final WidgetTester tester;
  final OverTabsRig rig;
  final FakeFetcher fetcher;
  final SwitchLicense license;
  final NoRunner runner;
  final FakeLinkOpener opener;

  /// The plugin install every song of this app belongs to.
  final installId = testInstallId(1);

  ProviderContainer get container => rig.container;
  AppDatabase get db => container.read(appDatabaseProvider);

  var _drops = 0;

  /// Installs (or revives) the plugin; [source] tells a repository install
  /// from a file one (which gets another account).
  Future<PluginRow> install({
    PluginSource source = repoSource,
    List<String> hosts = const ['*.audius.co'],
    Map<String, String> script = _withPages,
  }) async {
    // The startup sweep of the package folders runs on the test's clock.
    var up = false;
    unawaited(
      container
          .read(pluginServicesProvider)
          .queue
          .startup
          .then((_) => up = true),
    );
    await pumpUntil(tester, () => up, what: 'the plugin startup');
    final row = await tester.runAsync(() async {
      final json = streamingWith(hosts: hosts, script: script);
      final package = packageOf(json, {
        for (final f in script.values) 'src/$f': 'function execute(i) {}',
      });
      final folder = await container
          .read(pluginFilesProvider)
          .write(installId, package);
      final (_, row) = await container
          .read(pluginRowsProvider)
          .installOrRevive(installId, draftOf(package, folder), source);
      return row;
    });
    await settle();
    return row!;
  }

  /// Removes the plugin, as Settings does: the row stays as a tombstone.
  Future<void> remove() async {
    await tester.runAsync(() async {
      final (_, folder) = await container
          .read(pluginRowsProvider)
          .remove(installId);
      if (folder != null) {
        await container
            .read(pluginFilesProvider)
            .deleteFolder(installId, folder);
      }
    });
    await settle();
  }

  /// Lets real database streams reach the widgets.
  Future<void> settle() => settleIo(tester, rounds: 6, andSettle: true);

  /// Stores [songTitle] of [row] with its ids (the ones the plugin gave) and
  /// puts it, among [_filler] songs of the same plugin, into Favorites.
  /// Returns its id.
  Future<TrackId> seedFavorites(PluginRow row, {bool withRefs = true}) async {
    final target = await tester.runAsync(() async {
      final source = await addSourceRow(db, row);
      final ids = <TrackId>[];
      for (final t in _filler) {
        ids.add(await _track(source, t, artist: 'Various', album: null));
      }
      final target = await _track(
        source,
        songTitle,
        artist: songArtists,
        album: songAlbum,
        webUrl: songLink,
        extra: withRefs ? encodeCardRefs(null, _refs) : null,
      );
      ids.insert(18, target);
      await container
          .read(playlistStoreProvider)
          .addToPlaylists(tracks: ids, playlistUids: [PlaylistUids.favorites]);
      return target;
    });
    return target!;
  }

  Future<TrackId> _track(
    int source,
    String title, {
    String? artist,
    String? album,
    String? webUrl,
    String? extra,
  }) async {
    final id = await db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            uid: 'u-${_drops++}-$title',
            sourceId: source,
            locator: 'loc-$title',
            relPath: 'loc-$title',
            title: title,
            status: const Value(TrackStatus.remote),
            addedAt: 1000,
            updatedAt: 1000,
            artist: Value(artist),
            album: Value(album),
            webUrl: Value(webUrl),
          ),
        );
    if (extra != null) {
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion(trackId: Value(id), extraTags: Value(extra)),
          );
    }
    return TrackId(id);
  }

  /// Opens Favorites the way a tab does.
  Future<void> openFavorites() async {
    await rig.go(LibraryLocations.playlist(PlaylistUids.favorites));
    await settle();
  }

  /// No plugin script ran and nothing was fetched.
  void expectQuiet() {
    expect(runner.called, isFalse, reason: 'no plugin script ran');
    expect(fetcher.calls, isEmpty, reason: 'no request was made');
  }
}

Future<int> addSourceRow(AppDatabase db, PluginRow row) async {
  final id = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: 'src-${row.installId}',
          kind: SourceKind.plugin,
          name: row.name,
          root: Value(row.installId),
          addedAt: 1000,
          updatedAt: 1000,
        ),
      );
  await db.customStatement('UPDATE sources SET account = ? WHERE id = ?', [
    pluginSourceAccount(row),
    id,
  ]);
  return id;
}

/// The app at the size of a phone (412) or a desktop window (1440). Nothing
/// is installed yet: [SongInfoApp.install] does it.
Future<SongInfoApp> pumpSongInfoApp(
  WidgetTester tester, {
  required bool wide,
  FakeDetailBrowse? browse,
}) async {
  final fetcher = FakeFetcher((_) async => throw StateError('offline'));
  final license = SwitchLicense();
  final runner = NoRunner();
  final opener = FakeLinkOpener();
  var tick = 1000;
  final List<Override> plugins = [
    documentPickerProvider.overrideWithValue(
      FakeDocumentPicker()..onRead = (_, _) async => throw StateError('unused'),
    ),
    scriptCheckerProvider.overrideWithValue(FakeChecker()),
    pluginFetcherProvider.overrideWithValue(fetcher),
    licenseServiceProvider.overrideWithValue(license),
    pluginClockProvider.overrideWithValue(() => tick += 10),
    pluginRunnerProvider.overrideWithValue(runner),
  ];
  final rig = await pumpOverTabs(
    tester,
    wide: wide,
    width: wide ? 1440 : 412,
    height: wide ? 900 : 892,
    browse: browse,
    pluginOverrides: plugins,
    overrides: [
      onlineSongEntryProvider.overrideWithValue(const OnlineSongEntryImpl()),
      linkOpenerProvider.overrideWithValue(opener),
    ],
  );
  return SongInfoApp._(tester, rig, fetcher, license, runner, opener);
}

/// An album page that cannot load (the plugin's call fails).
class AlbumDown extends FakeDetailBrowse {
  @override
  Future<OnlineResult<DetailRead>> album(
    DeclaredScripts scripts,
    String id, {
    String? next,
    String? albumTitle,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async => const OnlineFailed(OnlineFailure(OnlineFailureKind.gone));
}
