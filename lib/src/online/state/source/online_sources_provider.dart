import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/async_join.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/source/source_list.dart';
import 'online_source_prefs_provider.dart';

/// The streaming plugins as the sources list: ordered, with the current
/// source resolved and the Free lock applied (the store's rule and inputs).
/// Loading and read errors pass through; nothing here writes.
final onlineSourcesProvider = Provider<AsyncValue<OnlineSourcesView>>((ref) {
  final installed = ref.watch(installedPluginsProvider);
  final unlocked = ref.watch(pluginStreamingUnlockedProvider);
  // Like the store: an unknown activity counts as no missing folder.
  final missing =
      ref.watch(pluginActivityProvider).value?.missing.keys.toSet() ??
      const <String>{};
  final prefs = ref.watch(onlineSourcePrefsProvider);
  final rows = ref.watch(pluginRowsProvider);
  if (installed.hasError) {
    return asyncFailure(installed.error!, installed.stackTrace!, 'sources');
  }
  if (!installed.hasValue) return const AsyncLoading();
  final entries = <SourceEntry>[];
  for (final row in installed.requireValue) {
    if (row.pluginKind != PluginKind.streaming) continue;
    final manifest = rows.manifestOf(row);
    entries.add(
      SourceEntry(
        installId: row.installId,
        name: row.name,
        broken: manifest == null,
        capabilities: manifest == null
            ? null
            : OnlineCapabilities.fromScripts(manifest.scripts.keys),
      ),
    );
  }
  return AsyncData(
    buildSourceList(
      entries: entries,
      missing: missing,
      unlocked: unlocked,
      prefs: prefs,
    ),
  );
});

/// The source shown as current; null while loading or with none usable.
final currentOnlineSourceProvider = Provider<String?>(
  (ref) => ref.watch(onlineSourcesProvider.select((v) => v.value?.currentId)),
);

/// True only when the list and the activity are known and [installId] is
/// locked; false while either loads or failed, so a pending read never sends
/// the user away.
final onlineSourceLockedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  installId,
) {
  final activityKnown = ref.watch(
    pluginActivityProvider.select((a) => a.hasValue),
  );
  if (!activityKnown) return false;
  return ref.watch(
    onlineSourcesProvider.select(
      (v) => v.value?.lockedIds.contains(installId) ?? false,
    ),
  );
});
