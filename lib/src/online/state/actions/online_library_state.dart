import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/row_uids.dart';
import '../../../database/state/database_providers.dart';
import '../../../database/tables.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/online_library_locators.dart';
import '../../domain/contract/online_card.dart';

/// One-shot lookup of which song locators of a remote source are in the
/// library.
final onlineLibraryLocatorsProvider = Provider<OnlineLibraryLocators>(
  (ref) => OnlineLibraryLocators(ref.watch(appDatabaseProvider)),
);

/// Canonical `sources.uid` of a streaming plugin install.
String pluginSourceUid(PluginRow row, String installId) =>
    sourceUidForRemote(SourceKind.plugin, pluginSourceAccount(row), installId);

/// Whether [card] of streaming plugin [installId] is currently in the library.
///
/// Returns `false` when the plugin is missing, not streaming, or has no source
/// row yet.
Future<bool> onlineCardInLibrary(
  ProviderContainer container,
  String installId,
  OnlineCard card,
) async {
  final row = container.read(installedPluginProvider(installId)).value;
  if (row == null || row.kind != PluginKind.streaming.wire) return false;
  final locators = await container.read(onlineLibraryLocatorsProvider).read(
    pluginSourceUid(row, installId),
    [card.id],
  );
  return locators.contains(card.id);
}
