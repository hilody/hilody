import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;

import '../../test/online/ui/menus/save_support.dart' show FakeSavePlaylist;
import '../../test/online/ui/online_ui_support.dart';
import '../../test/support/fake_playback_commands.dart';
import '../../test/support/memory_settings_store.dart';
import 'online_rig_favorites.dart';
import 'online_rows_data.dart';
import 'online_rows_script.dart';

/// The providers that put the scripted source, the fake player and the fake
/// actions under the real source root and detail routes.
List<Override> rowsOverrides(
  RowsScript script,
  RowsPlayer play,
  OnlineRigFavorites favourites,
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
  ...favourites.overrides,
  copyableLinkProvider.overrideWith((ref, key) async => true),
  playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
  onlineSavePlaylistProvider.overrideWithValue(FakeSavePlaylist()),
];
