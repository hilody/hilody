import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/state/plugin_store_providers.dart';

final _log = Logger('online.lastTabs');

const maxLastTabs = 50;

/// The tab each source page was left on, by install id. The tab is kept by
/// its title: a plugin may reorder its tabs.
class LastTabs {
  const LastTabs([this.titles = const {}]);

  /// Oldest entry first.
  final Map<String, String> titles;

  /// Throws [FormatException] for a value of the wrong shape (the setting
  /// then falls back to the default).
  factory LastTabs.decode(Object? json) {
    if (json is! Map) throw FormatException('not a map');
    if (json.length > maxLastTabs) throw const FormatException('too many');
    final titles = <String, String>{};
    for (final e in json.entries) {
      final k = e.key;
      final v = e.value;
      if (k is! String || v is! String) {
        throw FormatException('bad entry');
      }
      titles[k] = v;
    }
    return LastTabs(Map.unmodifiable(titles));
  }

  Object? encode() => titles;

  /// Moves [installId] to the newest place; the oldest entry goes at the cap.
  LastTabs remember(String installId, String title) {
    final next = {
      for (final e in titles.entries)
        if (e.key != installId) e.key: e.value,
      installId: title,
    };
    while (next.length > maxLastTabs) {
      next.remove(next.keys.first);
    }
    return LastTabs(Map.unmodifiable(next));
  }

  LastTabs prunedTo(Set<String> installIds) => LastTabs(
    Map.unmodifiable({
      for (final e in titles.entries)
        if (installIds.contains(e.key)) e.key: e.value,
    }),
  );
}

/// Settings key `online.lastTabs`.
final Setting<LastTabs> lastTabsSetting = Setting(
  'online.lastTabs',
  const LastTabs(),
  decode: LastTabs.decode,
  encode: (v) => v.encode(),
);

class LastTabsNotifier extends SettingNotifier<LastTabs> {
  LastTabsNotifier() : super(lastTabsSetting);

  /// Writes the tab [title] [installId] was left on.
  void remember(String installId, String title) {
    final next = state.remember(installId, title);
    // Prune only when the installed list is known: an unknown list must not
    // wipe the entries of sources that are merely not loaded yet.
    final installed = ref.read(installedPluginsProvider).value;
    final value = installed == null
        ? next
        : next.prunedTo({for (final r in installed) r.installId});
    unawaited(
      set(value).catchError((Object e) {
        _log.warning('Saving the last tab failed: ${e.runtimeType}');
      }),
    );
  }
}

final lastTabsProvider = NotifierProvider<LastTabsNotifier, LastTabs>(
  LastTabsNotifier.new,
);
