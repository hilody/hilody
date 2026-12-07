import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/online/data/run/online_browse_client.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/actions/online_copy_link.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:kanaru/src/online/state/actions/online_save_playlist.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/store_ops.dart'
    show pluginIconProvider;

import '../../test/online/ui/menus/menu_support.dart' show CountingWriter;
import '../../test/online/ui/menus/save_support.dart' show FakeSavePlaylist;
import '../../test/online/ui/online_ui_support.dart';
import '../../test/support/fake_favorites.dart';
import '../../test/support/fake_playback_commands.dart';
import '../../test/support/memory_settings_store.dart';
import 'online_rows_data.dart';
import 'online_rows_script.dart';

/// The providers that put the scripted source, the fake player and the fake
/// actions under the real source root and detail routes.
List<Override> rowsOverrides(
  RowsScript script,
  RowsPlayer play,
  RowsFavourites favourites,
  MemorySettingsStore settings,
) => <Override>[
  settingsStoreProvider.overrideWithValue(settings),
  installedPluginsProvider.overrideWith(
    (ref) => Stream.value([audiusInstalled()]),
  ),
  pluginRowsProvider.overrideWithValue(OnlineTestRows(rowsScripts)),
  pluginActivityProvider.overrideWith(
    (ref) => Stream.value(const PluginActivitySnapshot()),
  ),
  pluginStreamingUnlockedProvider.overrideWithValue(true),
  pluginIconProvider.overrideWith((ref, id) async => null),
  installedPluginProvider(sourceId).overrideWithValue(AsyncData(audius())),
  pluginConfigStatusProvider.overrideWith(
    (ref, id) => ref.watch(testConfigStatus),
  ),
  onlineFavoriteLocatorsProvider.overrideWith(
    (ref, installId) => favourites.stream,
  ),
  pluginRunnerProvider.overrideWithValue(script.runner),
  // No isolate: it needs the real event loop the widget binding owns.
  onlineBrowseClientProvider.overrideWith(
    (ref) => OnlineBrowseClient(
      script.runner,
      ref.watch(onlineRunQueueProvider),
      () async => <String>{},
      run: <R>(f) async => f(),
    ),
  ),
  onlineCapabilitiesProvider(sourceId)
      .overrideWithValue(OnlineCapabilities.fromScripts(rowsScripts.keys)),
  nowPlayingProvider.overrideWith((ref) => play.nowPlaying),
  onlinePlayActionProvider.overrideWithValue(play),
  onlineTrackWriterProvider.overrideWithValue(CountingWriter()),
  onlineFavoriteActionProvider.overrideWithValue(favourites),
  favoritesControllerProvider.overrideWithValue(FakeFavorites.recording()),
  copyableLinkProvider.overrideWith((ref, key) async => true),
  playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
  onlineSavePlaylistProvider.overrideWithValue(FakeSavePlaylist()),
];
