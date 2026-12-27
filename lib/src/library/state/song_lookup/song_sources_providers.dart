import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/song_lookup/song_lookup_client.dart' show songPlugins;
import '../../domain/song_lookup/song_sources.dart';

export '../../domain/song_lookup/song_sources.dart' show SongSource;

/// Every installed song info plugin, in install order; null until the
/// installed plugins are known.
final songSourcesProvider = Provider<List<SongSource>?>((ref) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return null;
  return [
    for (final row in songPlugins(
      rows,
      ref.watch(pluginRowsProvider).manifestOf,
    ))
      SongSource(row.installId, row.name),
  ];
});
