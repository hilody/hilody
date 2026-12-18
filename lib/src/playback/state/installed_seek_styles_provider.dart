import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../plugins/data/store/plugin_row_types.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/state/alerts_provider.dart';
import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../domain/plugin_seek_style.dart';
import '../domain/seek_bar_style.dart';
import '../domain/seek_style_resolver.dart';
import 'installed_skin_seek_styles_provider.dart';
import 'seek_bar_style_provider.dart';

final _log = Logger('seek_styles');

/// The subset of [pluginAlertsProvider] that [InstalledSeekStylesNotifier]
/// cares about: whether alerts have settled (value or error) and the alerts
/// flagged on seek bar plugins. Compared by value so unrelated activity ticks
/// do not rebuild the seek styles list.
class _SeekAlerts {
  const _SeekAlerts({required this.settled, required this.byId});

  final bool settled;
  final Map<String, Set<PluginAlert>> byId;

  @override
  bool operator ==(Object other) {
    if (other is! _SeekAlerts ||
        settled != other.settled ||
        byId.length != other.byId.length) {
      return false;
    }
    for (final entry in byId.entries) {
      final otherSet = other.byId[entry.key];
      if (otherSet == null ||
          entry.value.length != otherSet.length ||
          !entry.value.containsAll(otherSet)) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    settled,
    Object.hashAllUnordered(
      byId.entries.map(
        (e) => Object.hash(e.key, Object.hashAllUnordered(e.value)),
      ),
    ),
  );
}

/// Every installed seek bar plugin, readable or not. Loading while the
/// installed plugins or their alerts load for the first time; an error when
/// the plugin list cannot be read. When at least one seek bar plugin is
/// installed, also waits for the first [pluginActivityProvider] snapshot (or
/// error) before emitting, so a plugin whose package folder is missing at
/// startup is not briefly drawn as readable before the startup scan reports
/// it. When no seek bar plugin is installed, or if the activity stream errors,
/// it does not wait. This wait depends on the startup scan finishing (scan
/// errors still emit a snapshot, while a hung scan keeps a stored plugin style
/// pending); tests that install a seek bar plugin must let
/// [pluginActivityProvider] emit (or override it).
///
/// Later reloads of the alerts (a new plugin installed) keep the last list
/// instead of going back to loading, so Now Playing does not hold its band
/// again. (A plugin removed while another plugin's config loads leaves the
/// list only when that load ends; the first load waits for every plugin's
/// config stream, of any kind.)
///
/// A plugin is unreadable when its manifest no longer parses, or the app's
/// own broken-plugin detection (`pluginAlertsProvider`) flags it (broken,
/// package folder missing, reinstall from file): one detection, not a second
/// one here. If the alerts themselves cannot be computed (another plugin's
/// config failed to load) the plugins are judged by their manifest alone.
final installedSeekStylesProvider =
    NotifierProvider<
      InstalledSeekStylesNotifier,
      AsyncValue<InstalledSeekStyles>
    >(InstalledSeekStylesNotifier.new);

class InstalledSeekStylesNotifier
    extends Notifier<AsyncValue<InstalledSeekStyles>> {
  InstalledSeekStyles? _last;

  /// The reason last logged per plugin, so a rebuild logs nothing new.
  final _logged = <String, UnreadableReason>{};

  @override
  AsyncValue<InstalledSeekStyles> build() {
    final live = ref.watch(installedPluginsProvider);
    if (live.hasError) return AsyncError(live.error!, live.stackTrace!);
    if (!live.hasValue) return const AsyncLoading();
    final seekbarIds = <String>{
      for (final row in live.requireValue)
        if (row.pluginKind == PluginKind.seekbar) row.installId,
    };
    // Depends on the startup scan finishing: scan errors still emit a snapshot,
    // while a hung scan keeps a stored plugin style pending.
    if (seekbarIds.isNotEmpty &&
        !ref.watch(
          pluginActivityProvider.select((a) => a.hasValue || a.hasError),
        )) {
      final last = _last;
      return last == null ? const AsyncLoading() : AsyncData(last);
    }
    final alerts = ref.watch(
      pluginAlertsProvider.select(
        (a) => _SeekAlerts(
          settled: a.hasValue || a.hasError,
          byId: {
            for (final id in seekbarIds)
              if (a.value?.of(id) case final flagged? when flagged.isNotEmpty)
                id: flagged,
          },
        ),
      ),
    );
    if (!alerts.settled) {
      final last = _last;
      return last == null ? const AsyncLoading() : AsyncData(last);
    }
    final rows = ref.watch(pluginRowsProvider);
    final styles = <InstalledSeekStyle>[];
    for (final row in live.requireValue) {
      if (row.pluginKind != PluginKind.seekbar) continue;
      final manifest = rows.manifestOf(row);
      final spec = manifest?.seekbar;
      final flagged = alerts.byId[row.installId] ?? const {};
      final reason = spec == null || flagged.contains(PluginAlert.broken)
          ? UnreadableReason.broken
          : flagged.contains(PluginAlert.packageMissing)
          ? UnreadableReason.packageMissing
          : flagged.contains(PluginAlert.reinstallFromFile)
          ? UnreadableReason.reinstallFromFile
          : null;
      if (reason == null) {
        _logged.remove(row.installId);
      } else if (_logged[row.installId] != reason) {
        _logged[row.installId] = reason;
        _log.info('A seek bar plugin cannot be drawn: ${reason.name}');
      }
      styles.add(
        InstalledSeekStyle(
          installId: row.installId,
          packageDir: row.packageDir,
          name: row.name,
          author: row.author,
          description: manifest?.description ?? '',
          revision: row.updatedAt,
          spec: spec,
          unreadable: reason,
        ),
      );
    }
    return AsyncData(_last = InstalledSeekStyles(styles));
  }
}

/// The stored style and ★ resolved against the installed plugins and skins:
/// the one source for Now Playing, the style page and the Giao diện label.
/// Compared by value, so it notifies only when something drawn or shown
/// changes.
final resolvedSeekStyleProvider = Provider<ResolvedSeekStyles>((ref) {
  final installed = ref.watch(installedSeekStylesProvider);
  final installedSkins = ref.watch(installedSkinSeekStylesProvider);
  final skinFailures = ref.watch(skinDecodeFailuresProvider);
  return resolveSeekStyle(
    ref.watch(seekStyleChoiceProvider),
    ref.watch(seekFallbackChoiceProvider),
    // An error (the installed list cannot be read) counts as empty: a stored
    // plugin or skin is then drawn as Vạch; loading stays pending.
    installed.hasError
        ? const {}
        : installed.hasValue
        ? installed.requireValue.byId
        : null,
    installedSkins: installedSkins.hasError
        ? const {}
        : installedSkins.hasValue
        ? installedSkins.requireValue.byId
        : null,
    skinDecodeFailures: skinFailures,
  );
});

/// The fallback style that is shown (and marked ★) on the style page: what
/// the resolver draws as the ★, reduced to the built-in kind it is based on
/// (a plugin or skin ★ is flat, squiggle or strands based; an unreadable one
/// is Thanh phẳng). While a stored ★ is pending it is the stored built-in
/// value. Every write still compares against `seekBarFallbackProvider`, never
/// this one.
final seekBarFallbackShownProvider = Provider<SeekBarFallback>((ref) {
  final shown = ref.watch(
    resolvedSeekStyleProvider.select((r) => r.shownFallback),
  );
  final base = switch (shown) {
    DrawnBuiltin(:final style) => style,
    DrawnPlugin(:final plugin) => plugin.base,
    DrawnSkin(:final skin) => skin.base,
    null => null,
  };
  return switch (base) {
    SeekBarStyle.squiggle => SeekBarFallback.squiggle,
    SeekBarStyle.strands => SeekBarFallback.strands,
    SeekBarStyle.flat => SeekBarFallback.flat,
    _ => ref.watch(seekBarFallbackProvider),
  };
});
