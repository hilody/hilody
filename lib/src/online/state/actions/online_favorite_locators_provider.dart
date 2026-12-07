import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/row_uids.dart';
import '../../../database/state/database_providers.dart';
import '../../../database/tables.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/online_favorite_locators.dart';

/// The plugin ids of the tracks of install [installId] that are in
/// Favorites, live. One stream for every row of the source; no plugin (not
/// installed, not streaming, still loading) or no source row yet gives an
/// empty set.
final onlineFavoriteLocatorsProvider = StreamProvider.autoDispose
    .family<Set<String>, String>((ref, installId) {
      final row = ref.watch(installedPluginProvider(installId)).value;
      if (row == null || row.kind != PluginKind.streaming.wire) {
        return Stream.value(const <String>{});
      }
      final sourceUid = sourceUidForRemote(
        SourceKind.plugin,
        pluginSourceAccount(row),
        installId,
      );
      return OnlineFavoriteLocators(ref.watch(appDatabaseProvider))
          .watch(sourceUid);
    });
