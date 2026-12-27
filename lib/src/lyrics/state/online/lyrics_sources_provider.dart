import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/playing_source_row.dart';
import '../../domain/online/source_order.dart';
import 'online_lookup_providers.dart' show onlineCacheStoreProvider;
import 'source_problem.dart';

final _log = Logger('lyrics_sources');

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

/// The install ids of the lyrics plugins as one value: it changes with the set
/// only, not with a write to a plugin row. Null while the plugins load.
final _lyricsIdsProvider = Provider<String?>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return null;
  return ([
    for (final row in rows)
      if (_isLyrics(row)) row.installId,
  ]..sort()).join(' ');
});

/// How the sources answered so far, read once for each set of plugins: lyrics
/// saved meanwhile must not reorder the sources under a running lookup. Empty
/// when the read fails, which leaves the install order.
final _historyProvider = FutureProvider<Map<String, SourceHistory>>((ref) {
  final ids = ref.watch(_lyricsIdsProvider);
  if (ids == null) return Completer<Map<String, SourceHistory>>().future;
  if (ids.isEmpty) return const {};
  return _readHistory(ref);
});

Future<Map<String, SourceHistory>> _readHistory(Ref ref) async {
  try {
    return await ref.read(onlineCacheStoreProvider).historyByProvider();
  } on Object catch (e) {
    _log.warning('source history failed: ${e.runtimeType}');
    return const {};
  }
}

/// Whether the plugin list, the order of the sources and the configuration
/// status of every lyrics plugin have a value. Until then the source list is
/// empty or a plugin looks askable, which is not "no plugin" or "ready":
/// callers show loading and ask nobody. A failing plugin stream stays "not
/// loaded" (the lyrics stay in the loading state); a failing status of one
/// plugin counts as loaded and that plugin is shown as broken.
final lyricsSourcesLoadedProvider = Provider<bool>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return false;
  // The first read only: a later one keeps the old order until it is done, so
  // lyrics on screen do not go back to loading.
  if (!ref.watch(_historyProvider).hasValue) return false;
  for (final row in rows) {
    if (!_isLyrics(row)) continue;
    if (ref.watch(pluginConfigStatusProvider(row.installId)).isLoading) {
      return false;
    }
  }
  return true;
});

/// The live lyrics plugins in the order they are asked ([orderSources]), each
/// with its problem. Callers wait for [lyricsSourcesLoadedProvider] before they
/// use it. Installed is used, wherever it came from; a removed plugin drops
/// out.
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
  return orderSources(installed, ref.watch(_historyProvider).value ?? const {});
});

/// The sources a lookup asks, in order: the row of the playing source, then
/// the lyrics plugins.
final lyricsSourceListProvider = Provider<List<LyricsSource>>(
  (ref) => [playingSourceRow, ...ref.watch(lyricsSourcesProvider)],
);
