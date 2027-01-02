import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/online_favorite_locators.dart';
import '../match/match_states.dart' show playMatchStoreProvider;
import '../online_data_providers.dart' show onlineCapabilitiesProvider;
import 'online_library_state.dart' show pluginSourceUid;

/// The plugin ids of the tracks of install [installId] that are in
/// Favorites, live. One stream for every row of the source; stays loading
/// while the plugin row loads and exposes errors when it fails, so callers
/// never read an unknown state as "not a favourite". A loaded missing or
/// non-streaming plugin, or no source row yet, gives an empty set.
final onlineFavoriteLocatorsProvider = StreamProvider.autoDispose
    .family<Set<String>, String>((ref, installId) {
      final plugin = ref.watch(installedPluginProvider(installId));
      if (plugin.hasError) {
        return Stream<Set<String>>.error(plugin.error!, plugin.stackTrace);
      }
      if (!plugin.hasValue) {
        final pending = StreamController<Set<String>>();
        ref.onDispose(pending.close);
        return pending.stream;
      }
      final row = plugin.requireValue;
      if (row == null || row.kind != PluginKind.streaming.wire) {
        return Stream.value(const <String>{});
      }
      // A view-only source's songs are in Favorites as their versions.
      if (ref.watch(onlineCapabilitiesProvider(installId))?.plays == false) {
        return ref.watch(playMatchStoreProvider).watchFavorites(installId);
      }
      final sourceUid = pluginSourceUid(row, installId);
      return OnlineFavoriteLocators(ref.watch(appDatabaseProvider))
          .watch(sourceUid);
    });

/// Whether [id] is in [state], null while that is unknown (loading or failed).
bool? favoriteMemberOf(AsyncValue<Set<String>> state, String id) {
  if (state.hasError || !state.hasValue) return null;
  return state.requireValue.contains(id);
}
