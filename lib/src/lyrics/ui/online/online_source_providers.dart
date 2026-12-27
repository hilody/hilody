import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/online/lyrics_sources_provider.dart';

final _kinds = {PluginKind.lyrics.wire, PluginKind.streaming.wire};

/// Whether the plugin [id] behind an online lyrics copy is gone: no installed
/// lyrics plugin has that install id. Decided from the installed list alone
/// (not from configuration or pauses, and an origin this build does not know
/// is still installed; a streaming plugin counts too, its own lyrics run
/// under its install id). False until the list is known, so a source is never
/// shown as removed while it is still loading.
final onlineSourceRemovedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  id,
) {
  final rows = ref.watch(installedPluginsProvider).value;
  if (rows == null) return false;
  return !rows.any((row) => row.installId == id && _kinds.contains(row.kind));
});

/// How many lyrics plugins are installed; null until the list is known.
final onlineSourceCountProvider = Provider.autoDispose<int?>(
  (ref) => ref.watch(lyricsSourcesLoadedProvider)
      ? ref.watch(lyricsSourcesProvider).length
      : null,
);
