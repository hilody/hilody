import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extension/domain/license.dart';
import '../../extension/state/extension_providers.dart';
import '../data/install/plugin_actions.dart';
import '../data/install/plugin_activity.dart';
import '../data/install/restore_reinstall.dart';
import '../data/logs/plugin_log_reader.dart';
import '../domain/install/free_rule.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'streaming_slot_preference.dart';
import 'update_downloads_provider.dart';
import 'web_session_provider.dart';

/// The Pro feature that lifts the Free music-source limit.
const multiStreamingFeature = ProFeature('plugins.multi-streaming');

/// Whether more than the Free limit of streaming plugins may work, for the
/// screens. It follows the license's `changes` through
/// `proFeatureStatusProvider`, so a purchase or an expiry while the app runs
/// updates the screens.
final pluginStreamingUnlockedProvider = Provider<bool>(
  (ref) =>
      ref.watch(proFeatureStatusProvider(multiStreamingFeature)) ==
      LicenseStatus.granted,
);

/// How many plugins of each slot Free installs, for the gate, the store list
/// and the install texts. The music rule itself reads `freeStreamingLimit`.
final freePluginLimitsProvider = Provider<Map<FreeSlot, int>>(
  (ref) => freePluginLimits,
);

/// Install, update, update all, repair, restore, remove and config writes,
/// all on the services' write queue.
final pluginActionsProvider = Provider<PluginActions>((ref) {
  final services = ref.watch(pluginServicesProvider);
  final actions = PluginActions(
    queue: services.queue,
    rows: ref.watch(pluginRowsProvider),
    repoRows: ref.watch(pluginRepoRowsProvider),
    files: ref.watch(pluginFilesProvider),
    config: ref.watch(pluginConfigStoreProvider),
    storage: ref.watch(pluginStorageStoreProvider),
    logs: ref.watch(pluginRunLogProvider),
    held: services.held,
    downloads: ref.watch(updateDownloadsProvider),
    catalogs: services.catalogs,
    runGate: services.runGate,
    // Read at every check; the provider follows the license's `changes`, so a
    // change of license applies to the next check.
    streamingUnlocked: () =>
        ref.read(proFeatureStatusProvider(multiStreamingFeature)) ==
        LicenseStatus.granted,
    streamingRecent: () => ref.read(streamingSlotPreferenceProvider),
    limits: ref.watch(freePluginLimitsProvider),
    startupRestore: services.startupRestore,
    findMissing: services.findMissingPackages,
    forgetSession: (id) => ref.read(webSessionProvider.notifier).revoke(id),
  );
  ref.onDispose(actions.activity.dispose);
  return actions;
});

/// Reads and clears a plugin's run log (`readLog`, `clearLog`, `logFolder`).
final pluginLogReaderProvider = Provider<PluginLogReader>(
  (ref) => ref.watch(pluginActionsProvider).logReader,
);

/// The startup restore: first read when the store or Settings opens
/// (`restore_trigger.dart`), it reinstalls plugins whose folder is missing, in
/// the background. Opening the store again retries what was offline with
/// `restorer.restoreMissing()`.
final pluginRestoreProvider = FutureProvider<List<RestoreOutcome>>(
  (ref) => ref.watch(pluginActionsProvider).restorer.restoreAtStartup(),
);

/// What the services are doing: updating ids, update-all progress, plugins
/// waiting for review or missing their folder.
final pluginActivityProvider = StreamProvider<PluginActivitySnapshot>(
  (ref) => ref.watch(pluginActionsProvider).activity.watch(),
);
