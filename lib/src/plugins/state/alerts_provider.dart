import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/install/sweep_and_restore.dart';
import '../data/store/plugin_config_values.dart';
import '../data/store/plugin_row_types.dart';
import '../domain/config/config_required.dart';
import '../domain/install/free_rule.dart';
import 'async_join.dart';
import '../domain/package/plugin_kind.dart';
import 'plugin_actions_provider.dart';
import 'plugin_store_providers.dart';
import 'streaming_slot_preference.dart';

enum PluginAlert {
  /// A required setting has no value.
  missingRequiredConfig,

  /// The package folder is gone and can be downloaded again.
  packageMissing,

  /// The stored manifest no longer reads.
  broken,

  /// The package folder is gone and only the user can pick the file again.
  reinstallFromFile,

  /// A streaming plugin past the Free limit without Pro (it is not restored
  /// or run).
  proRequired,
}

/// What needs the user's attention, per installed plugin.
class PluginAlerts {
  const PluginAlerts(this.byId);

  final Map<String, Set<PluginAlert>> byId;

  Set<PluginAlert> of(String installId) => byId[installId] ?? const {};

  /// Any plugin needs attention: the red dot on the plugins entry.
  bool get any => byId.isNotEmpty;
}

/// Alerts of every live plugin. A database error is the error state.
final pluginAlertsProvider = Provider<AsyncValue<PluginAlerts>>((ref) {
  final live = ref.watch(installedPluginsProvider);
  if (live.hasError) {
    return asyncFailure(live.error!, live.stackTrace!, 'alerts');
  }
  if (!live.hasValue) return const AsyncLoading();
  final rows = ref.watch(pluginRowsProvider);
  final configs = ref.watch(pluginConfigsProvider);
  if (configs.hasError) {
    return asyncFailure(configs.error!, configs.stackTrace!, 'alerts');
  }
  if (!configs.hasValue) return const AsyncLoading();
  final missing =
      ref.watch(pluginActivityProvider.select((a) => a.value?.missing)) ??
      const <String, RestoreAction>{};
  final unlocked = ref.watch(pluginStreamingUnlockedProvider);
  final byId = <String, Set<PluginAlert>>{};
  final streamingIds = [
    for (final row in live.requireValue)
      if (row.pluginKind == PluginKind.streaming) row.installId,
  ];
  final locked = lockedStreamingIds(
    unlocked: unlocked,
    liveStreamingIds: streamingIds,
    missingIds: missing.keys.toSet(),
    recent: ref.watch(streamingSlotPreferenceProvider),
  );
  for (final row in live.requireValue) {
    final alerts = <PluginAlert>{};
    final manifest = rows.manifestOf(row);
    if (manifest == null || row.pluginKind == null) {
      alerts.add(PluginAlert.broken);
    } else {
      final config =
          configs.requireValue[row.installId] ?? const PluginConfigData();
      if (missingRequiredConfig(
        manifest.config,
        resolveRunConfig(manifest.config, config),
      ).isNotEmpty) {
        alerts.add(PluginAlert.missingRequiredConfig);
      }
    }
    switch (missing[row.installId]) {
      case RestoreAction.download:
        alerts.add(PluginAlert.packageMissing);
      case RestoreAction.pickFile:
        alerts.add(PluginAlert.reinstallFromFile);
      case null:
    }
    // The slot rule is the install gate's: the others need Pro.
    if (row.pluginKind == PluginKind.streaming &&
        locked.contains(row.installId)) {
      alerts.add(PluginAlert.proRequired);
    }
    if (alerts.isNotEmpty) byId[row.installId] = alerts;
  }
  return AsyncData(PluginAlerts(byId));
});
