import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/playing_source_row.dart';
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

/// The live lyrics plugins in install order, each with its problem. Empty
/// until [lyricsSourcesLoadedProvider]. Installed is used, wherever it came
/// from; a removed plugin drops out.
final lyricsSourcesProvider = Provider<List<LyricsSource>>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return const [];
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
        enabled: true,
        problem: problem,
        pausedUntil: pausedUntil,
      ),
    );
  }
  return installed;
});

/// The sources a lookup asks, in order: the row of the playing source, then
/// the lyrics plugins.
final lyricsSourceListProvider = Provider<List<LyricsSource>>(
  (ref) => [playingSourceRow, ...ref.watch(lyricsSourcesProvider)],
);
