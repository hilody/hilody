import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../library/data/scan/title_language.dart';
import '../../library/state/scan/album_grouping_settings.dart';
import '../../library/state/scan/read_rules_settings.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_services_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../../plugins/state/source_problems_provider.dart';
import '../data/edits/plugin_track_rebuilder.dart';
import '../data/run/install_run_queue.dart';
import '../data/run/streaming_run_client.dart';
import '../data/tracks/online_track_writer.dart';
import '../domain/contract/online_capabilities.dart';

/// The one per-install run queue: the streaming and the browse client share
/// it, so a `stream` can cut a browse run of the same install.
final onlineRunQueueProvider = Provider<InstallRunQueue>(
  (ref) => InstallRunQueue(),
);

/// The ids of the streaming plugins the Free rule locks now. The proxy,
/// browse and search clients ask it through the lock gate, and only here: a
/// test overrides this one provider instead of the ones the plugin actions
/// watch.
final onlineStreamingLocksProvider = Provider<Future<Set<String>> Function()>(
  (ref) =>
      () => ref.read(pluginActionsProvider).gate.lockedIds(),
);

/// The only way the module runs `search`, `stream` and `autocomplete`.
final streamingRunClientProvider = Provider<StreamingRunClient>(
  (ref) => StreamingRunClient(
    ref.watch(pluginRunnerProvider),
    queue: ref.watch(onlineRunQueueProvider),
    lockedIds: ref.watch(onlineStreamingLocksProvider),
    onStreamQueued: (request) => ref
        .read(sourceProblemsProvider.notifier)
        .runStarted(request.installId, request.script, request.input),
    // Read on use: building a client must not open the database.
    refreshAlbums: (installId, cards) =>
        ref.read(onlineTrackWriterProvider).refreshAlbums(installId, cards),
  ),
);

final onlineTrackWriterProvider = Provider<OnlineTrackWriter>(
  (ref) => OnlineTrackWriter(
    ref.watch(appDatabaseProvider),
    ref.watch(pluginRowsProvider),
    ref.watch(pluginConfigStoreProvider),
    ref.watch(pluginStorageStoreProvider),
    detector: const RustTitleLanguageDetector(),
    readRules: () => ref.read(currentReadRulesProvider),
    albumGrouping: () => ref.read(currentAlbumGroupingProvider),
  ),
);

/// Rebuilds plugin songs after a tag save; the app gives it to the library.
final onlineTrackRebuilderProvider = Provider<PluginTrackRebuilder>(
  (ref) => PluginTrackRebuilder(
    () => ref.read(currentReadRulesProvider),
    () => ref.read(currentAlbumGroupingProvider),
  ),
);

/// What the manifest of one install says about its scripts.
sealed class ManifestScriptsRead {
  const ManifestScriptsRead();
}

/// The installs list is still loading.
class ManifestScriptsLoading extends ManifestScriptsRead {
  const ManifestScriptsLoading();
}

/// No such install, or it is not a streaming plugin.
class ManifestScriptsNotStreaming extends ManifestScriptsRead {
  const ManifestScriptsNotStreaming();
}

/// The manifest does not parse, or the installs list failed to load.
class ManifestScriptsUnreadable extends ManifestScriptsRead {
  const ManifestScriptsUnreadable();
}

/// The manifest's script keys with their files.
class ManifestScripts extends ManifestScriptsRead {
  const ManifestScripts(this.keyToFile);

  final Map<String, String> keyToFile;
}

/// Reads the manifest of the streaming plugin [installId] once, for the
/// providers that need its scripts.
ManifestScriptsRead readManifestScripts(Ref ref, String installId) {
  final installed = ref.watch(installedPluginProvider(installId));
  if (installed.hasError) return const ManifestScriptsUnreadable();
  if (!installed.hasValue) return const ManifestScriptsLoading();
  final row = installed.requireValue;
  if (row == null || row.kind != PluginKind.streaming.wire) {
    return const ManifestScriptsNotStreaming();
  }
  final manifest = ref.watch(pluginRowsProvider).manifestOf(row);
  if (manifest == null) return const ManifestScriptsUnreadable();
  return ManifestScripts(manifest.scripts);
}

/// What the streaming plugin [installId] offers; null when it is not
/// installed, not a streaming plugin, or its manifest does not parse.
final onlineCapabilitiesProvider = Provider.autoDispose
    .family<OnlineCapabilities?, String>((ref, installId) {
      // `.value` keeps the previous row through a stream error.
      final row = ref.watch(installedPluginProvider(installId)).value;
      if (row == null || row.kind != PluginKind.streaming.wire) return null;
      final manifest = ref.watch(pluginRowsProvider).manifestOf(row);
      if (manifest == null) return null;
      return OnlineCapabilities.fromScripts(manifest.scripts.keys);
    });
