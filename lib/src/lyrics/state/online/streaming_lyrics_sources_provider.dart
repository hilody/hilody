import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/source_prefs.dart';
import 'lyrics_sources_provider.dart';
import 'source_problem.dart';

/// The live streaming plugins whose manifest declares a `lyrics` script, by
/// install id, each with its problem and pause (the same rule as the lyrics
/// plugins). A plugin whose manifest does not parse, or whose configuration
/// is not read yet, is absent: nothing says it has lyrics. The switch is the
/// default one; the row of the source list decides the real one.
final streamingLyricsSourcesProvider = Provider<Map<String, LyricsSource>>((
  ref,
) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return const {};
  final sources = <String, LyricsSource>{};
  for (final row in rows) {
    if (row.kind != PluginKind.streaming.wire) continue;
    final manifest = ref
        .watch(pluginConfigStatusProvider(row.installId))
        .value
        ?.manifest;
    if (manifest == null || !manifest.scripts.containsKey('lyrics')) continue;
    final origin = lyricsOriginOf(row.origin) ?? LyricsSourceOrigin.repo;
    final (problem, pausedUntil) = sourceProblemOf(ref, row.installId);
    sources[row.installId] = LyricsSource(
      id: row.installId,
      name: row.name,
      version: row.version,
      origin: origin,
      enabled: defaultSourceEnabled(origin),
      problem: problem,
      pausedUntil: pausedUntil,
    );
  }
  return sources;
});
