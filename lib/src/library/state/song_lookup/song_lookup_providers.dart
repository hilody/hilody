import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_run_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/song_lookup/song_lookup_client.dart';

// What the sheet needs to read an answer.
export '../../data/song_lookup/song_lookup_client.dart'
    hide SongLookupClient, SongLookupPacer, songPlugins;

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
    plugins: () => container.read(installedPluginsProvider.future),
    manifestOf: ref.watch(pluginRowsProvider).manifestOf,
    watch: (onChange) {
      // Container listeners: they stay active although nothing may be
      // watching this provider.
      final plugins = container.listen(
        installedPluginsProvider,
        (_, next) => onChange(next.value),
      );
      return plugins.close;
    },
  );
  ref.onDispose(client.dispose);
  return client;
});
