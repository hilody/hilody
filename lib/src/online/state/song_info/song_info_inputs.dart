import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_services_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/link_rule_inputs.dart';
import '../../data/tracks/card_refs.dart';
import '../../data/tracks/card_refs_watch.dart';

final _log = Logger('online.song_info');

/// The artist and album ids stored for a song, live: an open page follows the
/// ids when a save changes them. A failed read leaves the last value (or
/// none), see [CardRefs.empty].
final storedCardRefsProvider = StreamProvider.autoDispose
    .family<CardRefs, TrackId>(
      (ref, id) => watchCardRefs(ref.watch(appDatabaseProvider), id),
    );

/// The credit of one song whose artist the user edited, live.
final editedArtistsProvider = StreamProvider.autoDispose
    .family<EditedArtists?, TrackId>(
      (ref, id) => watchEditedArtists(ref.watch(appDatabaseProvider), id),
    );

/// The storage map text of a plugin, live.
final _storageJsonProvider = StreamProvider.autoDispose.family<String, String>(
  (ref, installId) =>
      ref.watch(pluginStorageStoreProvider).watchJson(installId),
);

/// The link rule inputs of the live streaming plugin [installId], watched:
/// they follow the plugin row (update, reinstall, removal), its settings and
/// its storage. Null while any of them is still loading, after a failed read
/// (the type only is logged), and when the install is not a live streaming
/// plugin with a manifest that parses.
final liveLinkRuleProvider = Provider.autoDispose.family<LinkRule?, String>((
  ref,
  installId,
) {
  final row = ref.watch(installedPluginProvider(installId));
  final config = ref.watch(pluginConfigProvider(installId));
  final storage = ref.watch(_storageJsonProvider(installId));
  for (final v in [row, config, storage]) {
    if (v.hasError) {
      _log.warning('link rule read failed: ${v.error.runtimeType}');
      return null;
    }
    if (!v.hasValue) return null;
  }
  final live = row.requireValue;
  if (live == null || live.kind != PluginKind.streaming.wire) return null;
  final manifest = ref.watch(pluginRowsProvider).manifestOf(live);
  if (manifest == null) return null;
  return linkRuleOf(manifest, config.requireValue.values, storage.requireValue);
});
