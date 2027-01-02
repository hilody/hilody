import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/match/play_matcher.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../../support/fake_playback_commands.dart';
import '../../support/memory_settings_store.dart';
import '../tracks/tracks_test_support.dart';
import '../ui/match/match_ui_support.dart'
    show noPlayQueue, playingRow, playingSourcesProvider;
import 'match_fakes.dart';

/// A database with a view-only source (`Apple Music`) and one that plays
/// (`YouTube`), the real stores over it and a matcher the test answers.
class ViewOnlyEnv {
  ViewOnlyEnv._(
    this.db,
    this.rows,
    this.writer,
    this.store,
    this.infoRow,
    this.player,
  );

  final AppDatabase db;
  final PluginRows rows;
  final OnlineTrackWriter writer;
  final PlayMatchStore store;
  final PluginRow infoRow;
  final PluginRow player;
  final matcher = FakeMatcher();
  final commands = FakePlaybackCommands();

  String get info => infoRow.installId;
  String get yt => player.installId;

  static Future<ViewOnlyEnv> open() async {
    final db = openTestDb();
    final rows = PluginRows(db, clock: () => 1000);
    final infoRow = await installStreaming(
      rows,
      installId: testInstallId(),
      manifest: streamingWith(
        name: 'Apple Music',
        script: {'music.search': 'search.js'},
      ),
    );
    final player = await installStreaming(
      rows,
      installId: fileId('YouTube'),
      source: const PluginSource.file('yt.zip'),
      manifest: streamingWith(name: 'YouTube'),
    );
    final writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      now: () => 1000,
    );
    final store = PlayMatchStore(
      db,
      writer,
      rows,
      loadRows: (ids) => loadTrackInfos(db, ids),
      remoteSources: () => RemoteSources.unknown,
    );
    return ViewOnlyEnv._(db, rows, writer, store, infoRow, player);
  }

  /// A version of the view-only song [itemId], written and remembered as a
  /// lookup would.
  Future<TrackId> remember(String itemId, {String version = 'v1'}) =>
      store.saveCard(
        (installId: info, itemId: itemId),
        yt,
        track(version, title: 'Shape of You'),
        chosen: true,
      );

  PlayKey key(String itemId) => (installId: info, itemId: itemId);

  /// Songs of the view-only source that got a row of their own.
  Future<int> infoTracks() async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS c FROM tracks t JOIN sources s '
          'ON s.id = t.source_id WHERE s.uid LIKE ?',
          variables: [Variable<String>('%$info%')],
        )
        .getSingle();
    return row.read<int>('c');
  }

  List<Override> get overrides => overridesWith(matcher);

  /// [overrides] with [lookups] as the matcher.
  List<Override> overridesWith(PlayMatcher lookups) => [
    appDatabaseProvider.overrideWithValue(db),
    pluginRowsProvider.overrideWithValue(rows),
    installedPluginProvider(info).overrideWithValue(AsyncData(infoRow)),
    installedPluginProvider(yt).overrideWithValue(AsyncData(player)),
    onlineTrackWriterProvider.overrideWithValue(writer),
    playMatchStoreProvider.overrideWithValue(store),
    playMatcherProvider.overrideWithValue(lookups),
    libraryMembershipProvider.overrideWithValue(MembershipRepository(db)),
    favoritesControllerProvider.overrideWithValue(
      FavoritesRepository(db, now: () => 2000),
    ),
    playbackCommandsProvider.overrideWithValue(commands),
    playOverrulesProvider.overrideWithValue(ValueNotifier(0)),
    playQueueProvider.overrideWithValue(noPlayQueue),
    playingSourcesProvider.overrideWithValue(AsyncData([playingRow(yt)])),
    remoteSourcesProvider.overrideWithValue(
      RemoteSources({
        yt: const RemoteSourceEntry(
          name: 'YouTube',
          live: true,
          account: null,
          locked: false,
        ),
      }),
    ),
    settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
  ];
}
