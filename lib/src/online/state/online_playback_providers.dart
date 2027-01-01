import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/domain/remote_playback.dart';
import '../../playback/state/stream_store_provider.dart';
import '../../platform/state/network_cost_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../../plugins/domain/run/source_lyrics_port.dart';
import '../data/lyrics/online_source_lyrics.dart';
import '../data/playback/remote_playback_impl.dart';
import '../data/proxy/install_watcher.dart';
import '../data/proxy/plugin_stream_cache.dart';
import '../../playback/data/stream_proxy/proxy_limits.dart';
import 'online_data_providers.dart';

export 'online_data_providers.dart' show onlineStreamingLocksProvider;

/// Sizes and times of the playback proxy. Only tests override it.
final onlineProxyLimitsProvider = Provider<ProxyLimits>(
  (ref) => const ProxyLimits(),
);

/// Plugin streams for the player. App-lifetime: a plain provider (never
/// `autoDispose`) that watches nothing, so the instance, its server and its
/// port outlive every rebuild around it. It closes the server on dispose.
/// Tests override this provider, not `remotePlaybackProvider` (the app
/// overrides that one once, in `lib/hilody.dart`).
final onlineRemotePlaybackProvider = Provider<RemotePlayback>((ref) {
  final configs = ref.read(pluginConfigStoreProvider);
  final impl = OnlineRemotePlayback(
    rows: ref.read(pluginRowsProvider),
    runs: ref.read(streamingRunClientProvider),
    http: ref.read(pluginHttpClientProvider),
    lockedIds: ref.read(onlineStreamingLocksProvider),
    limits: ref.read(onlineProxyLimitsProvider),
    cache: PluginStreamCache(
      ref.read(streamStoreProvider),
      (installId) async => (await configs.read(installId)).values,
      filler: ref.read(nextFillerProvider),
    ),
    // Read, not watched: the network source belongs to its own provider.
    networkCost: ref.read(networkCostProvider),
  );
  ref.onDispose(() => unawaited(impl.close()));
  return impl;
});

/// The `music.lyrics` script of streaming plugins, for the lyrics module. Keeps its
/// own view of the live installs (the account check) and closes it on dispose.
final onlineSourceLyricsProvider = Provider<SourceLyricsPort>((ref) {
  final installs = InstallWatcher(ref.read(pluginRowsProvider), onDrop: (_) {});
  ref.onDispose(() => unawaited(installs.close()));
  return OnlineSourceLyrics(
    runs: ref.read(streamingRunClientProvider),
    lockedIds: ref.read(onlineStreamingLocksProvider),
    viewOf: (id) async {
      // The first rows snapshot may not have arrived yet.
      if (!installs.isReady) {
        await installs.ready.timeout(const Duration(seconds: 2));
      }
      return installs.view(id);
    },
  );
});
