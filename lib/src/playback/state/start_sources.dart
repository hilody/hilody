import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../media/domain/remote_sources.dart';
import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/remote_sources_provider.dart';
import '../data/start_guard.dart';

final _log = Logger('start_guard');

/// How long a play waits for the state of the plugin sources when its list
/// holds online songs only. Tests override it.
final startGuardWaitProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 2),
);

/// The install ids the player's own gate locks now (Pro state, folders on
/// disk, last-used sources): what the start guard asks. A provider so a screen
/// test can answer it without the plugin services behind it.
final startLockedIdsProvider = Provider<Future<Set<String>> Function()>(
  (ref) =>
      () => ref.mounted
      ? ref.read(pluginActionsProvider).gate.lockedIds()
      : Future.value(const <String>{}),
);

/// The plugin source state once it is really loaded. Waits, inside one
/// [startGuardWaitProvider] limit, for the plugin rows (before them every song
/// reads as playable) and for the install ids the player's own gate locks: the
/// lock never comes from `RemoteSources`, so the caller agrees with what the
/// player itself would skip. Null on an error, on the limit and while unknown.
Future<StartSources?> loadStartSources(Ref ref) async {
  if (!ref.mounted) return null;
  try {
    ref.read(remoteSourcesProvider);
    final locked = await (() async {
      await ref.read(streamingPluginRowsProvider.future);
      return ref.read(startLockedIdsProvider)();
    })().timeout(ref.read(startGuardWaitProvider));
    if (!ref.mounted) return null;
    final sources = ref.read(remoteSourcesProvider);
    if (sources == RemoteSources.unknown) return null;
    return StartSources(sources: sources, locked: locked);
  } on Object catch (e) {
    _log.warning('waiting for the source state failed: ${e.runtimeType}');
    return null;
  }
}
