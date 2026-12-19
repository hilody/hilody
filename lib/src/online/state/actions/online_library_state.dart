import 'dart:async';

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

Future<PluginRow?> _readInstalledPlugin(
  ProviderContainer container,
  String installId, {
  Duration? timeout,
}) async {
  final completer = Completer<PluginRow?>();
  final sub = container.listen<AsyncValue<PluginRow?>>(
    installedPluginProvider(installId),
    (_, next) {
      if (completer.isCompleted) return;
      if (next.hasError) {
        completer.completeError(next.error!, next.stackTrace);
      } else if (next.hasValue) {
        completer.complete(next.requireValue);
      }
    },
  );
  try {
    final current = sub.read();
    if (current.hasError) {
      Error.throwWithStackTrace(
        current.error!,
        current.stackTrace ?? StackTrace.current,
      );
    }
    if (current.hasValue) return current.requireValue;
    return timeout == null
        ? await completer.future
        : await completer.future.timeout(timeout);
  } finally {
    sub.close();
  }
}

/// Whether [card] of streaming plugin [installId] is currently in the library.
///
/// Waits while [installedPluginProvider] is loading and rethrows plugin-load
/// errors (matching `onlineFavoriteLocatorsProvider`). Returns `false` when
/// the loaded plugin is missing, not streaming, or has no source row yet.
Future<bool> onlineCardInLibrary(
  ProviderContainer container,
  String installId,
  OnlineCard card, {
  Duration? timeout,
}) async {
  final row = await _readInstalledPlugin(
    container,
    installId,
    timeout: timeout,
  );
  if (row == null || row.kind != PluginKind.streaming.wire) return false;
  final locators = await container.read(onlineLibraryLocatorsProvider).read(
    pluginSourceUid(row, installId),
    [card.id],
  );
  return locators.contains(card.id);
}
