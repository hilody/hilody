import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/playing_source_row.dart';
import '../../domain/online/source_prefs.dart';
import '../lyrics_settings.dart';
import 'source_problem.dart';

/// The origin of a plugin row as the lyrics module knows it; null for one
/// this build does not know.
LyricsSourceOrigin? lyricsOriginOf(String wire) =>
    switch (PluginOrigin.fromWire(wire)) {
      PluginOrigin.repo => LyricsSourceOrigin.repo,
      PluginOrigin.file => LyricsSourceOrigin.file,
      PluginOrigin.link => LyricsSourceOrigin.link,
      null => null,
    };

bool _isLyrics(PluginRow row) => row.kind == PluginKind.lyrics.wire;

/// Whether the plugin list and the configuration status of every lyrics
/// plugin have a value. Until then the source list is empty or a plugin looks
/// askable, which is not "no plugin" or "ready": callers show loading and
/// ask nobody. A failing plugin stream stays "not loaded" (the lyrics stay in
/// the loading state); a failing status of one plugin counts as loaded and
/// that plugin is shown as broken.
final lyricsSourcesLoadedProvider = Provider<bool>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return false;
  for (final row in rows) {
    if (!_isLyrics(row)) continue;
    if (ref.watch(pluginConfigStatusProvider(row.installId)).isLoading) {
      return false;
    }
  }
  return true;
});

/// The live lyrics plugins in the user's order, each with its switch and
/// problem. Empty until [lyricsSourcesLoadedProvider]. A plugin that was never
/// ordered follows the saved ones in install order and starts on only when it
/// came from a repository; a removed plugin drops out.
final lyricsSourcesProvider = Provider<List<LyricsSource>>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return const [];
  final saved = ref.watch(lyricsOnlineSourcesProvider);
  final installed = <LyricsSource>[];
  for (final row in rows) {
    if (!_isLyrics(row)) continue;
    final origin = lyricsOriginOf(row.origin);
    if (origin == null) continue;
    final (problem, pausedUntil) = sourceProblemOf(ref, row.installId);
    installed.add(
      LyricsSource(
        id: row.installId,
        name: row.name,
        version: row.version,
        origin: origin,
        enabled: defaultSourceEnabled(origin),
        problem: problem,
        pausedUntil: pausedUntil,
      ),
    );
  }
  return applySourcePrefs(saved, installed);
});

/// The whole source list the user orders: the row "Nguồn đang phát" and the
/// lyrics plugins, in the saved order. With no saved entry the row is first
/// and on. The plugins arrive already ordered, so applying the saved list
/// again keeps their order and switches.
final lyricsSourceListProvider = Provider<List<LyricsSource>>((ref) {
  final saved = ref.watch(lyricsOnlineSourcesProvider);
  return applySourcePrefs(withPlayingRow(saved), [
    playingSourceRow,
    ...ref.watch(lyricsSourcesProvider),
  ]);
});

/// What the user can do to the source list: switch one source and move one.
/// Each writes the whole list as it will be (`[{id, on}]`, the row included),
/// so a source that was never saved gets its place and switch fixed from then
/// on. Nothing is written until the plugin list is known: before that the
/// list is just the row, and a write would wipe the saved order.
class LyricsSourceActions {
  LyricsSourceActions(this._ref);

  final Ref _ref;

  bool get _loaded => _ref.read(lyricsSourcesLoadedProvider);

  /// Returns whether the switch changed (false for an unknown id, the same
  /// value or a list not loaded yet: nothing is written).
  Future<bool> setEnabled(String id, bool on) async {
    if (!_loaded) return false;
    final prefs = prefsOf(_ref.read(lyricsSourceListProvider));
    final at = prefs.indexWhere((p) => p.id == id);
    if (at < 0 || prefs[at].on == on) return false;
    prefs[at] = SourcePref(id, on: on);
    await _ref.read(lyricsOnlineSourcesProvider.notifier).set(prefs);
    return true;
  }

  /// Applies the order the user saw ([orderedIds], from the list on screen)
  /// to the list as it is now: ids that are gone drop out, sources that
  /// appeared since go after the others in their current order. When
  /// [orderedIds] lacks the row "Nguồn đang phát" (a list of plugins only)
  /// the row keeps its present index. Nothing is written when the order does
  /// not change.
  Future<void> reorder(List<String> orderedIds) async {
    if (!_loaded) return;
    final fresh = prefsOf(_ref.read(lyricsSourceListProvider));
    final byId = {for (final p in fresh) p.id: p};
    final keepRow = !orderedIds.contains(playingSourceId);
    final next = <SourcePref>[
      for (final id in orderedIds.toSet())
        if (byId.containsKey(id)) byId[id]!,
    ];
    final placed = {for (final p in next) p.id};
    next.addAll(fresh.where((p) => !placed.contains(p.id)));
    if (keepRow) {
      final row = next.indexWhere((p) => p.id == playingSourceId);
      final at = fresh.indexWhere((p) => p.id == playingSourceId);
      if (row >= 0 && at >= 0) {
        final pref = next.removeAt(row);
        next.insert(at.clamp(0, next.length), pref);
      }
    }
    if (next.length == fresh.length &&
        [for (final p in next) p.id].join('\u0000') ==
            [for (final p in fresh) p.id].join('\u0000')) {
      return;
    }
    await _ref.read(lyricsOnlineSourcesProvider.notifier).set(next);
  }
}

final lyricsSourceActionsProvider = Provider<LyricsSourceActions>(
  LyricsSourceActions.new,
);
