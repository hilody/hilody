import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/row_uids.dart';
import '../../../database/state/database_providers.dart';
import '../../../database/tables.dart';
import '../../../library/domain/membership/saved_items.dart' show SavedRef;
import '../../../library/state/membership/membership_providers.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/lookup/online_library_locators.dart';
import '../../domain/contract/online_card.dart';
import '../match/match_states.dart' show playMatchStoreProvider;
import '../online_data_providers.dart' show onlineCapabilitiesProvider;

final _log = Logger('online.library_state');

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

/// Finds a ready copy by the same stable identity the writer uses, including
/// the install account. A kept track need not be in the library.
Future<int?> existingOnlineTrackId(
  ProviderContainer container,
  String installId,
  String locator,
) async {
  final row = await _readInstalledPlugin(
    container,
    installId,
    timeout: const Duration(milliseconds: 500),
  );
  if (row == null) return null;
  final uid = trackUid(pluginSourceUid(row, installId), locator);
  final db = container.read(appDatabaseProvider);
  final track = await (db.select(
    db.tracks,
  )..where((t) => t.uid.equals(uid))).getSingleOrNull();
  return track?.id;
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
  // A view-only source's song is in the library as its version.
  if (container.read(onlineCapabilitiesProvider(installId))?.plays == false) {
    final match = await container.read(playMatchStoreProvider).matchedOf((
      installId: installId,
      itemId: card.id,
    ));
    if (match == null) return false;
    final inside = await container.read(libraryMembershipProvider).inLibraryOf([
      match.track,
    ]);
    return inside.contains(match.track);
  }
  final locators = await container.read(onlineLibraryLocatorsProvider).read(
    pluginSourceUid(row, installId),
    [card.id],
  );
  return locators.contains(card.id);
}

/// Maps a saveable online collection [kind] to its `saved_items.kind` value,
/// or `null` for non-saveable kinds (tracks, artists, etc.).
String? savedItemKindOf(OnlineCardKind kind) => switch (kind) {
  OnlineCardKind.album => SavedItemKind.album,
  OnlineCardKind.playlist => SavedItemKind.playlistRemote,
  _ => null,
};

/// Formats the display artist/owner line stored in `SavedItemSnapshot`.
String savedArtistLine(
  OnlineCardKind kind, {
  List<CardRef> artists = const [],
  String? subtitle,
  String? fallback,
}) {
  if (artists.isNotEmpty) return artists.map((a) => a.name).join(', ');
  if (kind == OnlineCardKind.playlist) return fallback?.trim() ?? '';
  final sub = subtitle?.trim();
  if (sub != null && sub.isNotEmpty) return sub;
  return fallback?.trim() ?? '';
}

/// Reads the canonical [SavedRef] and current saved state of an online album or
/// playlist from local storage (never calls the plugin).
Future<({SavedRef? ref, bool saved})> onlineSavedStateOf(
  ProviderContainer container,
  String installId,
  OnlineCardKind kind,
  String remoteId, {
  Duration? timeout,
}) async {
  final savedKind = savedItemKindOf(kind);
  if (savedKind == null) return (ref: null, saved: false);
  final watch = timeout == null ? null : (Stopwatch()..start());
  final row = await _readInstalledPlugin(
    container,
    installId,
    timeout: timeout,
  );
  if (row == null || row.kind != PluginKind.streaming.wire) {
    return (ref: null, saved: false);
  }
  final ref = (
    sourceUid: pluginSourceUid(row, installId),
    kind: savedKind,
    remoteId: remoteId,
  );
  final future = container.read(savedItemsProvider).savedRemoteIds(
    ref.sourceUid,
    ref.kind,
    [ref.remoteId],
  );
  final Duration? remaining;
  if (timeout == null) {
    remaining = null;
  } else {
    final left = timeout - watch!.elapsed;
    if (left <= Duration.zero) {
      throw TimeoutException('saved state read timed out', timeout);
    }
    remaining = left;
  }
  final savedIds = remaining == null
      ? await future
      : await future.timeout(remaining);
  return (ref: ref, saved: savedIds.contains(ref.remoteId));
}

/// Same as [onlineSavedStateOf], falling back to unsaved on timeout or error
/// (logging the exception type only) so menus still open immediately.
Future<({SavedRef? ref, bool saved})> readOnlineSavedStateOrUnsaved(
  ProviderContainer container,
  String installId,
  OnlineCardKind kind,
  String remoteId, {
  required Duration timeout,
}) async {
  try {
    return await onlineSavedStateOf(
      container,
      installId,
      kind,
      remoteId,
      timeout: timeout,
    );
  } on Object catch (e) {
    _log.warning('saved state check failed: ${e.runtimeType}');
    return (ref: null, saved: false);
  }
}

/// Whether the album or playlist (kind, remote id) of install (first) is in the
/// library, live; false for any other kind.
final onlineSavedProvider = StreamProvider.autoDispose
    .family<bool, (String installId, OnlineCardKind kind, String remoteId)>((
      ref,
      key,
    ) {
      final (installId, kind, remoteId) = key;
      final savedKind = savedItemKindOf(kind);
      final row = ref.watch(installedPluginProvider(installId)).value;
      if (savedKind == null ||
          row == null ||
          row.kind != PluginKind.streaming.wire) {
        return Stream.value(false);
      }
      return ref.watch(savedItemsProvider).watchSaved((
        sourceUid: pluginSourceUid(row, installId),
        kind: savedKind,
        remoteId: remoteId,
      ));
    });
