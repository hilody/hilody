import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/database.dart';
import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/state/plugin_run_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/song_lookup/song_lookup_client.dart';

// What the sheet needs to ask and to read an answer.
export '../../../database/database.dart' show PluginRow;
export '../../../plugins/data/run/run_cancel.dart' show RunCancel;
export '../../data/song_lookup/song_lookup_client.dart'
    hide SongLookupClient, SongLookupPacer, pickSongPlugin, songPlugins;

bool _bool(Object? json) {
  if (json is bool) return json;
  throw FormatException('not a bool: $json');
}

/// `library.song_lookup`: may the app send a song's title and artist to a
/// metadata plugin when the user asks.
final Setting<bool> songLookupSetting = Setting(
  'library.song_lookup',
  false,
  decode: _bool,
  encode: (v) => v,
);

final songLookupEnabledProvider = settingNotifierProvider(songLookupSetting);

/// The plugin a lookup would use now; null without one. The sheet watches it
/// to notice a removal or update.
final songLookupPluginProvider = Provider<PluginRow?>(
  (ref) => pickSongPlugin(
    ref.watch(installedPluginsProvider).value ?? const [],
    ref.watch(pluginRowsProvider).manifestOf,
  ),
);

/// Watches nothing and is never disposed: the time of the last run survives.
final songLookupPacerProvider = Provider<SongLookupPacer>(
  (ref) => SongLookupPacer(),
);

final songLookupClientProvider = Provider<SongLookupClient>((ref) {
  // A lookup may still be running when this provider is rebuilt, and its `ref`
  // is then unusable.
  final container = ref.container;
  final client = SongLookupClient(
    runner: ref.watch(pluginRunnerProvider),
    pacer: ref.watch(songLookupPacerProvider),
    enabled: () => container.read(songLookupEnabledProvider),
    plugins: () => container.read(installedPluginsProvider.future),
    manifestOf: ref.watch(pluginRowsProvider).manifestOf,
    watch: (onChange) {
      // Container listeners: they stay active although nothing may be
      // watching this provider.
      final enabled = container.listen(
        songLookupEnabledProvider,
        (_, _) => onChange(container.read(installedPluginsProvider).value),
      );
      final plugins = container.listen(
        installedPluginsProvider,
        (_, next) => onChange(next.value),
      );
      return () {
        enabled.close();
        plugins.close();
      };
    },
  );
  ref.onDispose(client.dispose);
  return client;
});
