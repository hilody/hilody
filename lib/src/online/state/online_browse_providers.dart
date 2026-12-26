import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../data/run/online_browse_client.dart';
import '../domain/contract/declared_scripts.dart';
import '../domain/contract/source_scripts.dart';
import 'online_data_providers.dart';
import 'source/online_sources_provider.dart';

/// The only way the module runs browse, detail and resolve scripts.
final onlineBrowseClientProvider = Provider<OnlineBrowseClient>(
  (ref) => OnlineBrowseClient(
    ref.watch(pluginRunnerProvider),
    ref.watch(onlineRunQueueProvider),
    ref.watch(onlineStreamingLocksProvider),
    // Read on use: building a client must not open the database.
    refreshAlbums: (installId, cards) =>
        ref.read(onlineTrackWriterProvider).refreshAlbums(installId, cards),
  ),
);

/// The scripts of the online source [installId]: ready only when the
/// manifest is read and the Free lock is known to be off. While the lock
/// state loads the source is still loading (no flash of "locked"); a lock
/// state that failed counts as unreadable (fail closed). Equal values do not
/// notify.
final onlineSourceScriptsProvider = Provider.autoDispose
    .family<SourceScripts, String>((ref, installId) {
      final manifest = readManifestScripts(ref, installId);
      switch (manifest) {
        case ManifestScriptsLoading():
          return const SourceScriptsLoading();
        case ManifestScriptsNotStreaming():
          return const SourceNotInstalled();
        case ManifestScriptsUnreadable():
          return const SourceUnreadable();
        case ManifestScripts(:final keyToFile):
          final (activityFailed, activityReady) = ref.watch(
            pluginActivityProvider.select((a) => (a.hasError, a.hasValue)),
          );
          final sources = ref.watch(onlineSourcesProvider);
          if (activityFailed || sources.hasError) {
            return const SourceUnreadable();
          }
          if (!activityReady || !sources.hasValue) {
            return const SourceScriptsLoading();
          }
          if (sources.requireValue.lockedIds.contains(installId)) {
            return const SourceLocked();
          }
          return SourceReady(DeclaredScripts(installId, keyToFile));
      }
    });
