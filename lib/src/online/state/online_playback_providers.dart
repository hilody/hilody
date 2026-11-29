import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/domain/remote_playback.dart';
import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/playback/remote_playback_impl.dart';
import '../data/proxy/proxy_limits.dart';
import 'online_data_providers.dart';

/// The ids of the streaming plugins the Free rule locks now. The proxy asks
/// it through the lock gate, and only here: a test overrides this one
/// provider instead of the ones the plugin actions watch.
final onlineStreamingLocksProvider = Provider<Future<Set<String>> Function()>(
  (ref) =>
      () => ref.read(pluginActionsProvider).gate.lockedIds(),
);

/// Sizes and times of the playback proxy. Only tests override it.
final onlineProxyLimitsProvider = Provider<ProxyLimits>(
  (ref) => const ProxyLimits(),
);

/// Plugin streams for the player. App-lifetime: a plain provider (never
/// `autoDispose`) that watches nothing, so the instance, its server and its
/// port outlive every rebuild around it. It closes the server on dispose.
/// Tests override this provider, not `remotePlaybackProvider` (the app
/// overrides that one once, in `lib/kanaru.dart`).
final onlineRemotePlaybackProvider = Provider<RemotePlayback>((ref) {
  final impl = OnlineRemotePlayback(
    rows: ref.read(pluginRowsProvider),
    runs: ref.read(streamingRunClientProvider),
    http: ref.read(pluginHttpClientProvider),
    lockedIds: ref.read(onlineStreamingLocksProvider),
    limits: ref.read(onlineProxyLimitsProvider),
  );
  ref.onDispose(() => unawaited(impl.close()));
  return impl;
});
