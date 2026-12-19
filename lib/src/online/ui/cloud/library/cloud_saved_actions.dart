import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/membership/saved_items.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/membership/membership_providers.dart';
import '../../../../library/ui/membership/saved_item_flows.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart'
    show menuLoadLimit;
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../domain/contract/online_card.dart';
import '../../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../../state/actions/online_library_state.dart' show savedItemKindOf;
import '../../menus/online_save_flow.dart' show guardOnlineLibrarySave;
import '../cloud_kinds.dart';

/// Maps a cloud collection to its `saved_items.kind` value, or `null` when
/// the cloud kind does not support saved collections (e.g. WebDAV).
String? cloudSavedItemKind(CloudKind kind, {required bool isPlaylist}) =>
    kind == CloudKind.subsonic
    ? savedItemKindOf(
        isPlaylist ? OnlineCardKind.playlist : OnlineCardKind.album,
      )
    : null;

/// Reads whether [ref] is saved locally, returning `null` on timeout or error
/// (logging only the exception type) so callers never offer a wrong menu row.
Future<bool?> tryReadCloudSaved(
  ProviderContainer container,
  SavedRef ref, {
  required Logger log,
}) async {
  try {
    final savedIds = await container
        .read(savedItemsProvider)
        .savedRemoteIds(ref.sourceUid, ref.kind, [ref.remoteId])
        .timeout(menuLoadLimit);
    return savedIds.contains(ref.remoteId);
  } on Object catch (e) {
    log.warning('cloud saved item check failed: ${e.runtimeType}');
    return null;
  }
}

/// Deduplicates [songs] by locator, keeping the first occurrence.
List<CloudSongItem> dedupeCloudSongs(List<CloudSongItem> songs) {
  final seen = <String>{};
  return [
    for (final s in songs)
      if (seen.add(s.locator)) s,
  ];
}

/// Deduplicates [songs], applies the 1000-song cap, and builds the matching
/// [SavedItemSnapshot] and completeness flags.
({
  List<CloudSongItem> songs,
  SavedItemSnapshot snapshot,
  bool complete,
  bool capped,
})
prepareCloudSavedPayload({
  required String title,
  required String artistLine,
  int? year,
  int? declaredSongCount,
  required List<CloudSongItem> songs,
}) {
  final unique = dedupeCloudSongs(songs);
  final overflow =
      unique.length > maxPagedRows || (declaredSongCount ?? 0) > maxPagedRows;
  final capped = overflow && unique.length >= maxPagedRows;
  final toSave = unique.length > maxPagedRows
      ? unique.take(maxPagedRows).toList()
      : unique;
  final complete =
      !capped && declaredSongCount != null && songs.length == declaredSongCount;
  return (
    songs: toSave,
    snapshot: SavedItemSnapshot(
      title: title,
      artistLine: artistLine,
      year: year,
      trackCount: toSave.length,
      capped: capped,
    ),
    complete: complete,
    capped: capped,
  );
}

/// Saves a cloud album or playlist to the Library under the per-collection
/// in-flight guard and shows the shared save toast.
Future<void> saveCloudSongsToLibrary(
  ProviderContainer container,
  BuildContext root, {
  required String accountUid,
  required String savedKind,
  required String remoteId,
  required String title,
  required String artistLine,
  int? year,
  int? declaredSongCount,
  required List<CloudSongItem> songs,
}) => guardOnlineLibrarySave(
  container,
  (accountUid: accountUid, kind: savedKind, remoteId: remoteId),
  () => saveCloudSongsToLibraryGuarded(
    container,
    root,
    accountUid: accountUid,
    savedKind: savedKind,
    remoteId: remoteId,
    title: title,
    artistLine: artistLine,
    year: year,
    declaredSongCount: declaredSongCount,
    songs: songs,
  ),
);

/// Same as [saveCloudSongsToLibrary] when the caller already holds
/// [guardOnlineLibrarySave] (e.g. covering a card detail fetch beforehand).
Future<void> saveCloudSongsToLibraryGuarded(
  ProviderContainer container,
  BuildContext root, {
  required String accountUid,
  required String savedKind,
  required String remoteId,
  required String title,
  required String artistLine,
  int? year,
  int? declaredSongCount,
  required List<CloudSongItem> songs,
}) async {
  if (!root.mounted) return;
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  final payload = prepareCloudSavedPayload(
    title: title,
    artistLine: artistLine,
    year: year,
    declaredSongCount: declaredSongCount,
    songs: songs,
  );
  if (payload.songs.isEmpty) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryAddToLibraryFailed);
    }
    return;
  }
  await saveItemAndSay(
    root,
    () => container
        .read(browseTrackWriterProvider)
        .saveItem(
          accountUid,
          kind: savedKind,
          remoteId: remoteId,
          snapshot: payload.snapshot,
          songs: payload.songs,
          complete: payload.complete,
          capped: payload.capped,
        ),
    name: title,
    cap: maxPagedRows,
  );
}

/// Refreshes an already-saved Subsonic album or playlist on detail page open.
/// Never writes for an unsaved item and logs failures by exception type only.
Future<void> refreshCloudSavedCollection(
  ProviderContainer container, {
  required CloudKind kind,
  required String accountUid,
  required String remoteId,
  required bool isPlaylist,
  required String title,
  required String artistLine,
  int? year,
  int? declaredSongCount,
  required List<CloudSongItem> songs,
  required Logger log,
}) async {
  final savedKind = cloudSavedItemKind(kind, isPlaylist: isPlaylist);
  if (savedKind == null || songs.isEmpty) return;
  try {
    final savedIds = await container.read(savedItemsProvider).savedRemoteIds(
      accountUid,
      savedKind,
      [remoteId],
    );
    if (!savedIds.contains(remoteId)) return;
    final payload = prepareCloudSavedPayload(
      title: title,
      artistLine: artistLine,
      year: year,
      declaredSongCount: declaredSongCount,
      songs: songs,
    );
    if (payload.songs.isEmpty) return;
    await container
        .read(browseTrackWriterProvider)
        .refreshSavedItem(
          accountUid,
          kind: savedKind,
          remoteId: remoteId,
          snapshot: payload.snapshot,
          songs: payload.songs,
          complete: payload.complete,
          capped: payload.capped,
        );
  } on Object catch (e) {
    log.warning('cloud saved item refresh failed: ${e.runtimeType}');
  }
}

/// Tracks per-visit saved-collection refresh state for a cloud album or
/// playlist detail page, capping refreshes at [maxPerVisit] distinct loaded
/// detail payloads per `(kind, accountUid, remoteId)` visit.
final class CloudSavedDetailRefresher {
  CloudSavedDetailRefresher({this.maxPerVisit = 2});

  final int maxPerVisit;

  (CloudKind, String, String)? _trackedKey;
  int _refreshCount = 0;
  Object? _lastRefreshedDetail;
  bool _bgRefreshRequested = false;

  /// Resets the visit counters whenever `(kind, accountUid, remoteId)` changes.
  void trackVisit(CloudKind kind, String accountUid, String remoteId) {
    final key = (kind, accountUid, remoteId);
    if (_trackedKey != key) {
      _trackedKey = key;
      _refreshCount = 0;
      _lastRefreshedDetail = null;
      _bgRefreshRequested = false;
    }
  }

  /// Schedules a background refresh of an already-saved Subsonic collection
  /// when [responseAccountUid] and [responseId] match the route and the visit
  /// cap has not been reached.
  ///
  /// When [fromCache] is true (reopened in the same session from the in-memory
  /// browse cache), checks whether the item is saved and, if so, calls
  /// [onRefreshStale] once per visit so fresh server data replaces the cached
  /// view and enters the Library.
  void maybeRefresh(
    BuildContext context, {
    required bool Function() isMounted,
    required Object detail,
    required CloudKind kind,
    required String accountUid,
    required String remoteId,
    required String responseAccountUid,
    required String responseId,
    required bool isPlaylist,
    required String title,
    required String artistLine,
    int? year,
    int? declaredSongCount,
    required List<CloudSongItem> songs,
    required bool fromCache,
    bool shouldRefreshCache = true,
    required Future<void> Function() onRefreshStale,
    required Logger log,
  }) {
    if (kind != CloudKind.subsonic) return;
    if (responseAccountUid != accountUid || responseId != remoteId) return;
    final savedKind = cloudSavedItemKind(kind, isPlaylist: isPlaylist);
    if (savedKind == null) return;
    final visitKey = (kind, accountUid, remoteId);
    if (fromCache) {
      if (!shouldRefreshCache || _bgRefreshRequested) return;
      _bgRefreshRequested = true;
      final container = ProviderScope.containerOf(context, listen: false);
      unawaited(
        Future<void>.microtask(() async {
          if (!isMounted() || _trackedKey != visitKey) return;
          try {
            final savedIds = await container
                .read(savedItemsProvider)
                .savedRemoteIds(accountUid, savedKind, [remoteId]);
            if (!isMounted() ||
                _trackedKey != visitKey ||
                !savedIds.contains(remoteId)) {
              return;
            }
            await onRefreshStale();
          } on Object catch (e) {
            log.warning(
              'cloud saved item background refresh failed: ${e.runtimeType}',
            );
          }
        }),
      );
      return;
    }
    if (songs.isEmpty) return;
    if (_refreshCount >= maxPerVisit) return;
    if (identical(_lastRefreshedDetail, detail)) return;
    _refreshCount++;
    _lastRefreshedDetail = detail;
    final container = ProviderScope.containerOf(context, listen: false);
    unawaited(
      Future<void>.microtask(() async {
        if (!isMounted() || _trackedKey != visitKey) return;
        await refreshCloudSavedCollection(
          container,
          kind: kind,
          accountUid: accountUid,
          remoteId: remoteId,
          isPlaylist: isPlaylist,
          title: title,
          artistLine: artistLine,
          year: year,
          declaredSongCount: declaredSongCount,
          songs: songs,
          log: log,
        );
      }),
    );
  }
}
