import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_info.dart';
import '../../../domain/membership/library_membership.dart';
import '../../../domain/playlists/playlist_ids.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../../state/browse/selection_providers.dart';
import '../../../state/membership/membership_providers.dart';
import '../../../state/playlists/playlist_page_controller.dart';
import '../../../state/playlists/playlist_prefs_providers.dart';
import '../../../state/playlists/playlist_providers.dart';
import '../../library_locations.dart';
import '../../membership/membership_texts.dart' show unfavoriteCheckSubtitle;
import '../../playlist_common/playlist_labels.dart';
import '../playlist_removal_toasts.dart';

final _log = Logger('library.playlists');

/// The wait for the page route to finish leaving is bounded, so a route that
/// stays on screen cannot block the delete.
const _exitWait = Duration(seconds: 1);

/// Asks, then deletes playlist [summary] for good (the songs stay).
///
/// [pageRoute]: the route of the playlist's own page when the flow starts from
/// it (capture `ModalRoute.of(pageContext)` before calling), null otherwise.
/// With it the page is left first (pop, or go to the list when nothing is
/// below) and the delete waits for `pageRoute.completed`, which completes when
/// the exit animation ended and also when the route is disposed without one (a
/// `go`), at most 1 s. The page therefore never shows "not found" while it
/// slides away. If the page is no longer the current route after the
/// confirmation (the router moved meanwhile) nothing is popped: the delete just
/// runs. Everything used after an await was captured before it. A failure
/// shows a toast on the list page.
Future<void> deletePlaylistFlow(
  BuildContext context,
  PlaylistSummary summary, {
  ModalRoute<Object?>? pageRoute,
}) async {
  assert(!summary.isFavorites, 'Favorites cannot be deleted');
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(
    Navigator.of(context, rootNavigator: true).context,
  );
  final router = pageRoute == null ? null : GoRouter.of(context);
  final name = playlistDisplayName(l10n, summary);

  final confirmed = await confirmAction(
    context,
    title: l10n.playlistDeleteTitle(name),
    message: l10n.playlistDeleteBody(summary.trackCount),
    confirmLabel: l10n.playlistDeleteConfirm,
    destructive: true,
  );
  if (!confirmed) return;

  if (router != null && pageRoute != null && pageRoute.isCurrent) {
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(LibraryLocations.playlists);
    }
    await pageRoute.completed.timeout(_exitWait, onTimeout: () => null);
  }
  final bool deleted;
  try {
    deleted = await container
        .read(playlistStoreProvider)
        .deletePlaylist(summary.uid);
  } on Object catch (error, stack) {
    _log.warning('Deleting playlist ${summary.uid} failed', error, stack);
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.plScreensDeleteFailed);
    }
    return;
  }
  // The playlist is gone either way; a stale remembered sort is harmless.
  try {
    await container
        .read(playlistTrackSortsProvider.notifier)
        .forget(summary.uid);
  } on Object catch (error, stack) {
    _log.warning('Forgetting the sort of ${summary.uid} failed', error, stack);
  }
  // false: it was already gone, so there is nothing to announce.
  if (deleted && messenger.mounted) {
    showAppSnackBarOn(messenger, l10n.plScreensDeleted(name));
  }
}

/// Asks, then removes every song from Favorites with an Undo toast. On the
/// Favorites page the removal goes through the page's write gate (the list
/// updates at once); elsewhere straight to the store.
///
/// When [favorites] includes online songs in the library, offers an unchecked
/// option to also remove them from the library via confirmed-impact removal,
/// with one Undo SnackBar restoring remote membership first and Favorites
/// entries second.
Future<void> clearFavoritesFlow(
  BuildContext context,
  PlaylistDetail favorites, {
  int Function()? now,
}) async {
  assert(favorites.summary.isFavorites, 'Only Favorites is cleared');
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  final rootContext = Navigator.of(context, rootNavigator: true).context;
  final messenger = ScaffoldMessenger.of(rootContext);
  // The entries the user saw in the confirmation: songs ♥'d meanwhile stay.
  final uids = [for (final e in favorites.entries) e.uid];
  if (uids.isEmpty) return;

  final remoteCandidates = {
    for (final e in favorites.entries)
      if (e.info.status == TrackAvailability.remote) e.info.id,
  };
  if (remoteCandidates.isEmpty) {
    final confirmed = await confirmAction(
      context,
      title: l10n.playlistClearFavoritesTitle,
      message: l10n.playlistClearFavoritesBody(uids.length),
      confirmLabel: l10n.playlistClearFavoritesConfirm,
      destructive: true,
    );
    if (!confirmed || !rootContext.mounted) return;
    await _clearFavoritesEntries(rootContext, container, messenger, l10n, uids);
    return;
  }

  final membership = container.read(libraryMembershipProvider);
  final selection = container.read(librarySelectionProvider.notifier);
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  MembershipImpact impact;
  try {
    impact = await membership.impactOf(remoteCandidates);
  } on Object catch (e) {
    _log.warning(
      'Reading clear Favorites impact failed for ${remoteCandidates.length} '
      'songs: ${e.runtimeType}',
    );
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
    }
    return;
  }

  while (true) {
    final remoteInLib = impact.remoteInLibrary;
    if (remoteInLib.isEmpty) {
      if (!rootContext.mounted) return;
      final confirmed = await confirmAction(
        rootContext,
        title: l10n.playlistClearFavoritesTitle,
        message: l10n.playlistClearFavoritesBody(uids.length),
        confirmLabel: l10n.playlistClearFavoritesConfirm,
        destructive: true,
      );
      if (!confirmed || !rootContext.mounted) return;
      await _clearFavoritesEntries(
        rootContext,
        container,
        messenger,
        l10n,
        uids,
      );
      return;
    }

    if (!rootContext.mounted) return;
    final inPlaylists = remoteInLib
        .where((id) => impact.playlistsByTrack[id]?.isNotEmpty ?? false)
        .length;
    final savedHeld = remoteInLib.intersection(impact.savedHeld).length;
    final answer = await confirmWithCheck(
      rootContext,
      title: l10n.playlistClearFavoritesTitle,
      message: l10n.playlistClearFavoritesBody(uids.length),
      checkLabel: l10n.libraryUnfavoriteAlsoRemoveMany(remoteInLib.length),
      checkSubtitle: unfavoriteCheckSubtitle(
        l10n,
        single: false,
        inPlaylists: inPlaylists,
        savedHeld: savedHeld,
      ),
      confirmLabel: l10n.playlistClearFavoritesConfirm,
      confirmLabelChecked: l10n.playlistClearFavoritesConfirm,
      destructive: true,
      initial: false,
    );
    if (answer == null) return;
    if (!answer.checked) {
      if (!rootContext.mounted) return;
      await _clearFavoritesEntries(
        rootContext,
        container,
        messenger,
        l10n,
        uids,
      );
      return;
    }

    final timestamp = readNow();
    final ConfirmedRemoval<RemoteRemoval> outcome;
    try {
      outcome = await membership.removeRemoteConfirmed(
        remoteInLib,
        timestamp,
        confirmed: impact,
      );
    } on Object catch (e) {
      _log.warning(
        'Removing ${remoteInLib.length} online songs while clearing Favorites '
        'failed: ${e.runtimeType}',
      );
      if (messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
      }
      return;
    }

    switch (outcome) {
      case RemovalImpactChanged(impact: final fresh):
        impact = fresh;
        continue;
      case RemovalApplied(receipt: final remoteReceipt):
        final remainingUids = [
          for (final e in favorites.entries)
            if (!remoteInLib.contains(e.info.id)) e.uid,
        ];
        PlaylistRemoval? localRemoval;
        if (remainingUids.isNotEmpty) {
          try {
            localRemoval = await _removeFavoriteEntries(
              container,
              remainingUids,
            );
          } on Object catch (e) {
            if (remoteReceipt.oldAddedAt.isNotEmpty) {
              try {
                await membership.undoRemoteRemoval(remoteReceipt, readNow());
              } on Object catch (undoError) {
                _log.warning(
                  'Rolling back Favorites remote removal failed: '
                  '${undoError.runtimeType}',
                );
              }
            }
            if (e is PlaylistWriteFailure && e.cancelled) return;
            _log.warning(
              'Clearing ${remainingUids.length} remaining Favorites entries '
              'failed: ${e.runtimeType}',
            );
            if (messenger.mounted) {
              showAppSnackBarOn(messenger, l10n.playlistSaveFailed);
            }
            return;
          }
        }
        if (remoteReceipt.oldAddedAt.isNotEmpty) {
          selection.removeAll(remoteReceipt.oldAddedAt.keys);
        }
        if (remoteReceipt.oldAddedAt.isEmpty && localRemoval == null) return;

        showFavoriteRemovalToast(
          container: container,
          membership: membership,
          remoteReceipt: remoteReceipt,
          localRemoval: localRemoval,
          messenger: messenger,
          message: l10n.playlistClearedFavorites,
          l10n: l10n,
          readNow: readNow,
        );
        return;
    }
  }
}

/// The page may be covered or still loading. Wait for its edits but never
/// filter a database write through the entries currently shown on it.
Future<void> waitForFavoriteWrites(ProviderContainer container) async {
  final page = playlistPageProvider(PlaylistUids.favorites);
  if (container.read(page.exists)) {
    await container.read(page.notifier).afterWrites();
  }
}

/// Through the open page's queue, so its list updates at once.
Future<PlaylistRemoval?> _removeFavoriteEntries(
  ProviderContainer container,
  List<String> uids,
) {
  final page = playlistPageProvider(PlaylistUids.favorites);
  return container.read(page.exists)
      ? container.read(page.notifier).removeStored(uids)
      : container
            .read(playlistStoreProvider)
            .removeEntries(PlaylistUids.favorites, uids);
}

Future<void> _clearFavoritesEntries(
  BuildContext rootContext,
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  List<String> uids,
) async {
  try {
    final removal = await _removeFavoriteEntries(container, uids);
    if (removal == null || !rootContext.mounted) return;
    showRemovalToast(
      rootContext,
      container,
      removal,
      l10n.playlistClearedFavorites,
    );
  } on Object catch (error, stack) {
    reportRemovalFailure(
      error,
      stack,
      messenger,
      l10n,
      what: 'Clearing Favorites',
    );
  }
}

/// Keep local entry positions and remote membership together for Undo.
void showFavoriteRemovalToast({
  required ProviderContainer container,
  required LibraryMembership membership,
  required RemoteRemoval remoteReceipt,
  required PlaylistRemoval? localRemoval,
  required ScaffoldMessengerState? messenger,
  required String message,
  required AppLocalizations l10n,
  required int Function() readNow,
}) {
  final holder = container.read(playlistRemovalHolderProvider);
  if (localRemoval != null) holder.hold(localRemoval);
  if (messenger == null || !messenger.mounted) {
    unawaited(_commitBoth(membership, remoteReceipt, holder, localRemoval));
    return;
  }
  showAppSnackBarOn(
    messenger,
    message,
    actionLabel: l10n.libraryMenuUndo,
    onAction: () => unawaited(
      _undoRemovedFavorites(
        container: container,
        membership: membership,
        remoteReceipt: remoteReceipt,
        holder: holder,
        localRemoval: localRemoval,
        now: readNow(),
        messenger: messenger,
        l10n: l10n,
      ),
    ),
    onClosedWithoutAction: () =>
        unawaited(_commitBoth(membership, remoteReceipt, holder, localRemoval)),
  );
}

Future<void> _undoRemovedFavorites({
  required ProviderContainer container,
  required LibraryMembership membership,
  required RemoteRemoval remoteReceipt,
  required PlaylistRemovalHolder holder,
  required PlaylistRemoval? localRemoval,
  required int now,
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
}) async {
  if (localRemoval != null) holder.cancel(localRemoval);
  var ok = true;
  try {
    // Restore online library membership first so the database trigger sees
    // in_library = 1 and keeps the original added_at timestamp.
    if (remoteReceipt.oldAddedAt.isNotEmpty) {
      await membership.undoRemoteRemoval(remoteReceipt, now);
    }
    if (localRemoval != null) {
      final page = playlistPageProvider(localRemoval.playlistUid);
      final revived = container.read(page.exists)
          ? await container.read(page.notifier).undo(localRemoval)
          : await container
                .read(playlistStoreProvider)
                .undoRemoval(localRemoval);
      if (revived == 0) ok = false;
    }
  } on Object catch (e) {
    _log.warning(
      'Undoing Favorites removal failed for '
      '${remoteReceipt.oldAddedAt.length} online and '
      '${localRemoval?.entryUids.length ?? 0} local entries: '
      '${e.runtimeType}',
    );
    ok = false;
  }
  if (!ok && messenger.mounted) {
    showAppSnackBarOn(messenger, l10n.libraryMenuUndoFailed);
  }
}

Future<void> _commitBoth(
  LibraryMembership membership,
  RemoteRemoval remoteReceipt,
  PlaylistRemovalHolder holder,
  PlaylistRemoval? localRemoval,
) async {
  if (remoteReceipt.oldAddedAt.isNotEmpty) {
    try {
      await membership.commitRemoteRemoval(remoteReceipt);
    } on Object catch (e) {
      _log.warning(
        'Committing Favorites remote removal failed: ${e.runtimeType}',
      );
    }
  }
  if (localRemoval != null) {
    await holder.commit(localRemoval);
  }
}
