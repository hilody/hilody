import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/async_join.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/streaming_slot_preference.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/source/source_list.dart';
import '../../domain/source/source_prefs.dart';

/// The streaming plugins as the sources list: ordered, with the current
/// source resolved and the Free lock applied (the store's rule and inputs).
/// [get] is `ref.watch` inside a provider and `ref.read` where a provider may
/// not depend on this one (the prefs notifier checking a pick). Loading and
/// read errors pass through; nothing here writes.
AsyncValue<OnlineSourcesView> buildSourcesView(
  T Function<T>(ProviderListenable<T>) get,
  OnlineSourcePrefs prefs,
) {
  final installed = get(installedPluginsProvider);
  final unlocked = get(pluginStreamingUnlockedProvider);
  // Like the store: an unknown activity counts as no missing folder.
  final missing =
      get(pluginActivityProvider).value?.missing.keys.toSet() ??
      const <String>{};
  final recent = get(streamingSlotPreferenceProvider);
  final rows = get(pluginRowsProvider);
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
        playsMusic: row.takesMusicSlot,
        webPage: manifest?.webPage,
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
      recent: recent,
    ),
  );
}
