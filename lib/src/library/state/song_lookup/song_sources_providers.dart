import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/domain/sources/source_prefs.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/song_lookup/song_lookup_client.dart' show songPlugins;
import '../../domain/song_lookup/song_sources.dart';

export '../../domain/song_lookup/song_sources.dart' show SongSource;

/// `library.song_sources`: the user's order and switches of the song info
/// plugins, device-local.
final Setting<List<SourcePref>> songSourcesSetting = Setting(
  'library.song_sources',
  const [],
  decode: decodeSourcePrefs,
  encode: (prefs) => [for (final p in prefs) p.toJson()],
);

final songSourcePrefsProvider = settingNotifierProvider(songSourcesSetting);

/// Every song info plugin in the user's order; null until the installed
/// plugins are known.
final songSourcesProvider = Provider<List<SongSource>?>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return null;
  return applySongSourcePrefs(ref.watch(songSourcePrefsProvider), [
    for (final row in songPlugins(
      rows,
      ref.watch(pluginRowsProvider).manifestOf,
    ))
      SongSource(row.installId, row.name),
  ]);
});

/// Each writes the whole list as it will be; nothing while it is not known,
/// which would wipe the saved order.
class SongSourceActions {
  SongSourceActions(this._ref);

  final Ref _ref;

  Future<void> setEnabled(String id, bool on) async {
    final now = _ref.read(songSourcesProvider);
    if (now == null || !now.any((s) => s.id == id && s.enabled != on)) return;
    await _save([
      for (final s in now) SourcePref(s.id, on: s.id == id ? on : s.enabled),
    ]);
  }

  /// The order the user saw, applied to the list as it is now: ids that are
  /// gone drop out, new ones go last.
  Future<void> reorder(List<String> orderedIds) async {
    final now = _ref.read(songSourcesProvider);
    if (now == null) return;
    final byId = {for (final s in now) s.id: s};
    final next = [for (final id in orderedIds.toSet()) ?byId[id]];
    next.addAll(now.where((s) => !orderedIds.contains(s.id)));
    if (next.indexed.every((e) => e.$2.id == now[e.$1].id)) return;
    await _save([for (final s in next) SourcePref(s.id, on: s.enabled)]);
  }

  Future<void> _save(List<SourcePref> prefs) =>
      _ref.read(songSourcePrefsProvider.notifier).set(prefs);
}

final songSourceActionsProvider = Provider<SongSourceActions>(
  SongSourceActions.new,
);
