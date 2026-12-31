import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KSheetToastHost, confirmWithCheck, showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_ids.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/favorites_providers.dart';
import '../../state/membership/membership_providers.dart';
import '../../state/playlists/playlist_providers.dart';
import '../../state/track_search_provider.dart';
import '../playlists/dialogs/playlist_confirm_flows.dart'
    show waitForFavoriteWrites;
import '../playlists/playlist_removal_toasts.dart';
import 'membership_texts.dart';

final _log = Logger('library.membership');

/// Outcome of [confirmAndRemoveRemoteFavorite] for the Favorites page's
/// single-entry removal path.
enum RemoteUnfavoriteOutcome {
  /// User cancelled the dialog or the host context went away; nothing written.
  cancelled,

  /// Confirmed with "Also remove from library" unchecked (or the song is no
  /// longer an online library member); caller runs its normal removal.
  keepInLibrary,

  /// Confirmed with "Also remove from library" checked; removed from the
  /// library (including Favorites and playlists) and the Undo SnackBar is up.
  removedFromLibrary,

  /// Reading impact or writing the removal failed; error toast already shown.
  failed,
}

/// Adds [ids] to Favorites and announces "Added to Favorites and library" when
/// any of them was an online song not yet in the library (the database trigger
/// adds it to the library). When no online song was newly added to the library,
/// shows [fallbackToast] if supplied, else stays silent.
///
/// Returns `true` when the write succeeded, `false` on empty input or failure.
Future<bool> favoriteAndSay(
  BuildContext context,
  List<TrackId> ids, {
  String? fallbackToast,
  ProviderContainer? container,
}) async {
  final distinct = ids.toSet().toList();
  if (distinct.isEmpty) return false;
  final l10n = AppLocalizations.of(context);
  final scope = container ?? ProviderScope.containerOf(context, listen: false);
  final localMessenger = ScaffoldMessenger.maybeOf(context);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final rootMessenger = ScaffoldMessenger.maybeOf(root);
  final say = _favoriteNotice(context, localMessenger, rootMessenger);
  final membership = scope.read(libraryMembershipProvider);
  final favorites = scope.read(favoritesControllerProvider);
  final addedWithLibrary = l10n.libraryFavoriteAddedWithLibrary;
  final failedMessage = l10n.libraryFavoriteFailed;

  final bool addedRemoteToLibrary;
  try {
    final impact = await membership.impactOf(distinct);
    addedRemoteToLibrary = impact.remoteIds
        .difference(impact.remoteInLibrary)
        .isNotEmpty;
    await favorites.setFavorite(distinct, true);
  } on Object catch (e) {
    _log.warning('favoriting tracks failed: ${e.runtimeType}');
    say(failedMessage);
    return false;
  }

  if (addedRemoteToLibrary) {
    say(addedWithLibrary);
  } else if (fallbackToast != null) {
    say(fallbackToast);
  }
  return true;
}

/// Removes [ids] from Favorites, asking first when any of them is an online
/// song in the library.
///
/// - When no target is a favorited online song in the library, un-favorites
///   directly. Multiple songs get Undo, one stays silent.
/// - Cancel writes nothing and returns `false` so callers can restore state.
/// - Confirm with "Also remove from library" off un-favorites all [ids] and
///   offers Undo for multiple songs or a plain toast for one.
/// - Confirm with "Also remove from library" on removes the online songs via
///   [LibraryMembership.removeRemoteConfirmed] (re-asking if loss grew while
///   the dialog was open, taking the timestamp after confirmation), then
///   un-favorites the remaining songs (rolling back the first write on error),
///   and shows an Undo SnackBar that restores both and commits tombstones on
///   close.
Future<bool> unfavoriteAndSay(
  BuildContext context,
  List<TrackId> ids, {
  String? singleTitle,
  int Function()? now,
  ProviderContainer? container,
}) async {
  final distinct = ids.toSet().toList();
  if (distinct.isEmpty) return false;
  final l10n = AppLocalizations.of(context);
  final scope = container ?? ProviderScope.containerOf(context, listen: false);
  final localMessenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.maybeOf(context, rootNavigator: true);
  final root = navigator?.context ?? context;
  final rootMessenger = ScaffoldMessenger.maybeOf(root);
  final say = _favoriteNotice(context, localMessenger, rootMessenger);
  final membership = scope.read(libraryMembershipProvider);
  final favorites = scope.read(favoritesControllerProvider);
  final selection = scope.read(librarySelectionProvider.notifier);
  final undoLabel = l10n.libraryMenuUndo;
  final failedMessage = l10n.libraryFavoriteFailed;
  final undoFailedMessage = l10n.libraryMenuUndoFailed;
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  MembershipImpact impact;
  try {
    impact = await membership.impactOf(distinct);
  } on Object catch (e) {
    _log.warning('reading unfavorite impact failed: ${e.runtimeType}');
    say(failedMessage);
    return false;
  }

  Future<bool> removeMany() async {
    try {
      final store = scope.read(playlistStoreProvider);
      await waitForFavoriteWrites(scope);
      final playlist = await store.loadPlaylist(PlaylistUids.favorites);
      if (playlist == null) return false;
      final targets = distinct.toSet();
      final uids = [
        for (final entry in playlist.entries)
          if (targets.contains(entry.info.id)) entry.uid,
      ];
      if (uids.isEmpty) return true;
      final removal = await store.removeEntries(PlaylistUids.favorites, uids);
      // Another write may have removed all targets since loadPlaylist.
      if (removal == null) return true;
      if (root.mounted) {
        showRemovalToast(
          root,
          scope,
          removal,
          l10n.libraryUnfavoritedMany(removal.entryUids.length),
        );
      } else {
        await store.commitRemoval(removal);
      }
      return true;
    } on Object catch (e) {
      _log.warning('removing favorite entries failed: ${e.runtimeType}');
      say(failedMessage);
      return false;
    }
  }

  var resolvedTitle = singleTitle;
  while (true) {
    final targetRemote = impact.remoteInLibrary.intersection(
      impact.favoriteRemote,
    );
    if (targetRemote.isEmpty) {
      if (distinct.length > 1) return removeMany();
      try {
        await favorites.setFavorite(distinct, false);
      } on Object catch (e) {
        _log.warning('unfavoriting tracks failed: ${e.runtimeType}');
        say(failedMessage);
        return false;
      }
      return true;
    }

    if (resolvedTitle == null && distinct.length == 1) {
      resolvedTitle = await _lookupTitle(scope, distinct.single);
    }
    if (!root.mounted) return false;

    final inPlaylists = _playlistsCount(impact, targetRemote);
    final savedHeld = targetRemote.intersection(impact.savedHeld).length;
    final dialogText = unfavoriteDialogText(
      l10n,
      total: distinct.length,
      remoteCount: targetRemote.length,
      inPlaylists: inPlaylists,
      savedHeld: savedHeld,
      singleTitle: resolvedTitle,
    );
    final answer = await confirmWithCheck(
      root,
      title: dialogText.title,
      message: dialogText.body,
      checkLabel: dialogText.checkLabel,
      checkSubtitle: dialogText.checkSubtitle,
      confirmLabel: dialogText.confirmLabel,
      confirmLabelChecked: dialogText.confirmLabelChecked,
      destructiveWhenChecked: dialogText.destructiveWhenChecked,
      initial: false,
    );
    if (answer == null) return false;

    if (!answer.checked) {
      if (distinct.length > 1) return removeMany();
      final List<TrackId> removed;
      try {
        removed = await favorites.removeFavorites(distinct);
      } on Object catch (e) {
        _log.warning('unfavoriting tracks failed: ${e.runtimeType}');
        say(failedMessage);
        return false;
      }
      if (removed.isNotEmpty) {
        say(unfavoritedToastText(l10n, count: removed.length));
      }
      return true;
    }

    final timestamp = readNow();
    final ConfirmedRemoval<RemoteRemoval> outcome;
    try {
      outcome = await membership.removeRemoteConfirmed(
        targetRemote,
        timestamp,
        confirmed: impact,
      );
    } on Object catch (e) {
      _log.warning(
        'removing unfavorited online tracks from library failed: ${e.runtimeType}',
      );
      say(failedMessage);
      return false;
    }

    switch (outcome) {
      case RemovalImpactChanged(impact: final fresh):
        impact = fresh;
        continue;
      case RemovalApplied(:final receipt):
        final rest = [
          for (final id in distinct)
            if (!targetRemote.contains(id)) id,
        ];
        var unfavoritedRest = const <TrackId>[];
        if (rest.isNotEmpty) {
          try {
            unfavoritedRest = await favorites.removeFavorites(rest);
          } on Object catch (e) {
            _log.warning(
              'unfavoriting remaining tracks failed: ${e.runtimeType}',
            );
            if (receipt.oldAddedAt.isNotEmpty) {
              try {
                await membership.undoRemoteRemoval(receipt, readNow());
              } on Object catch (undoError) {
                _log.warning(
                  'rolling back online library removal failed: ${undoError.runtimeType}',
                );
              }
            }
            say(failedMessage);
            return false;
          }
        }

        final popped = receipt.oldAddedAt.isNotEmpty;
        if (popped) {
          selection.removeAll(receipt.oldAddedAt.keys);
          _popOverlays(navigator);
        }

        final totalRemoved = receipt.oldAddedAt.length + unfavoritedRest.length;
        if (totalRemoved == 0) return true;
        final undoMessenger = popped
            ? _liveMessenger(rootMessenger, null)
            : _liveMessenger(localMessenger, rootMessenger);
        if (undoMessenger == null) {
          if (popped) {
            unawaited(_commitRemote(membership, receipt));
          }
          return true;
        }
        final message = unfavoritedAndRemovedToastText(
          l10n,
          count: totalRemoved,
          singleTitle: unfavoritedRest.isEmpty && receipt.oldAddedAt.length == 1
              ? resolvedTitle
              : null,
        );
        showAppSnackBarOn(
          undoMessenger,
          message,
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoUnfavoriteAndRemove(
              membership: membership,
              favorites: favorites,
              receipt: receipt,
              rest: unfavoritedRest,
              now: readNow(),
              messenger: undoMessenger,
              failedMessage: undoFailedMessage,
            ),
          ),
          onClosedWithoutAction: popped
              ? () => unawaited(_commitRemote(membership, receipt))
              : null,
        );
        return true;
    }
  }
}

void Function(String) _favoriteNotice(
  BuildContext context,
  ScaffoldMessengerState? local,
  ScaffoldMessengerState? root,
) => (message) {
  if (context.mounted &&
      context.findAncestorWidgetOfExactType<KSheetToastHost>() != null) {
    KSheetToastHost.show(context, message);
  } else {
    _showPlainToast(local, root, message);
  }
};

/// Confirmation step for removing one online song from the Favorites page.
///
/// When the song is in the library, asks via [confirmWithCheck]. If the user
/// checks "Also remove from library", removes it through
/// [LibraryMembership.removeRemoteConfirmed] (re-asking on expanded impact,
/// taking the timestamp after confirm) and shows the Undo SnackBar.
Future<RemoteUnfavoriteOutcome> confirmAndRemoveRemoteFavorite(
  BuildContext context,
  TrackId id, {
  required String title,
  int Function()? now,
  ProviderContainer? container,
}) async {
  final l10n = AppLocalizations.of(context);
  final scope = container ?? ProviderScope.containerOf(context, listen: false);
  final localMessenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.maybeOf(context, rootNavigator: true);
  final root = navigator?.context ?? context;
  final rootMessenger = ScaffoldMessenger.maybeOf(root);
  final membership = scope.read(libraryMembershipProvider);
  final selection = scope.read(librarySelectionProvider.notifier);
  final undoLabel = l10n.libraryMenuUndo;
  final failedMessage = l10n.playlistSaveFailed;
  final undoFailedMessage = l10n.libraryMenuUndoFailed;
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  MembershipImpact impact;
  try {
    impact = await membership.impactOf([id]);
  } on Object catch (e) {
    _log.warning(
      'reading favorite page removal impact failed: ${e.runtimeType}',
    );
    _showPlainToast(localMessenger, rootMessenger, failedMessage);
    return RemoteUnfavoriteOutcome.failed;
  }

  while (true) {
    if (!impact.remoteInLibrary.contains(id)) {
      return RemoteUnfavoriteOutcome.keepInLibrary;
    }
    if (!root.mounted) return RemoteUnfavoriteOutcome.cancelled;

    final dialogText = unfavoriteDialogText(
      l10n,
      total: 1,
      remoteCount: 1,
      inPlaylists: _playlistsCount(impact, {id}),
      savedHeld: impact.savedHeld.contains(id) ? 1 : 0,
      singleTitle: title,
    );
    final answer = await confirmWithCheck(
      root,
      title: dialogText.title,
      message: dialogText.body,
      checkLabel: dialogText.checkLabel,
      checkSubtitle: dialogText.checkSubtitle,
      confirmLabel: dialogText.confirmLabel,
      confirmLabelChecked: dialogText.confirmLabelChecked,
      destructiveWhenChecked: dialogText.destructiveWhenChecked,
      initial: false,
    );
    if (answer == null) return RemoteUnfavoriteOutcome.cancelled;
    if (!answer.checked) return RemoteUnfavoriteOutcome.keepInLibrary;

    final timestamp = readNow();
    final ConfirmedRemoval<RemoteRemoval> outcome;
    try {
      outcome = await membership.removeRemoteConfirmed(
        [id],
        timestamp,
        confirmed: impact,
      );
    } on Object catch (e) {
      _log.warning(
        'removing online song from Favorites page failed: ${e.runtimeType}',
      );
      _showPlainToast(localMessenger, rootMessenger, failedMessage);
      return RemoteUnfavoriteOutcome.failed;
    }

    switch (outcome) {
      case RemovalImpactChanged(impact: final fresh):
        impact = fresh;
        continue;
      case RemovalApplied(:final receipt):
        if (receipt.oldAddedAt.isEmpty) {
          return RemoteUnfavoriteOutcome.cancelled;
        }
        selection.removeAll(receipt.oldAddedAt.keys);
        _popOverlays(navigator);
        if (rootMessenger == null || !rootMessenger.mounted) {
          unawaited(_commitRemote(membership, receipt));
          return RemoteUnfavoriteOutcome.removedFromLibrary;
        }
        showAppSnackBarOn(
          rootMessenger,
          unfavoritedAndRemovedToastText(l10n, count: 1, singleTitle: title),
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoRemoteOnly(
              membership,
              receipt,
              readNow(),
              rootMessenger,
              undoFailedMessage,
            ),
          ),
          onClosedWithoutAction: () =>
              unawaited(_commitRemote(membership, receipt)),
        );
        return RemoteUnfavoriteOutcome.removedFromLibrary;
    }
  }
}

/// Pops every overlay route (menus, sheets, dialogs, overlay pages) above the
/// current page on the root navigator without popping the page itself.
void _popOverlays(NavigatorState? navigator) {
  if (navigator == null || !navigator.mounted) return;
  navigator.popUntil(
    (route) => route.isFirst || route is! PopupRoute || route.settings is Page,
  );
}

ScaffoldMessengerState? _liveMessenger(
  ScaffoldMessengerState? preferred,
  ScaffoldMessengerState? fallback,
) {
  if (preferred != null && preferred.mounted) return preferred;
  if (fallback != null && fallback.mounted) return fallback;
  return null;
}

void _showPlainToast(
  ScaffoldMessengerState? preferred,
  ScaffoldMessengerState? fallback,
  String message,
) {
  final messenger = _liveMessenger(preferred, fallback);
  if (messenger != null) {
    showAppSnackBarOn(messenger, message);
  }
}

int _playlistsCount(MembershipImpact impact, Set<TrackId> targets) => targets
    .where((id) => impact.playlistsByTrack[id]?.isNotEmpty ?? false)
    .length;

Future<String?> _lookupTitle(ProviderContainer container, TrackId id) async {
  try {
    final result = await container.read(trackLookupProvider).playableOf([
      id.value,
    ]);
    return result.visible.firstOrNull?.title;
  } on Object catch (e) {
    _log.warning('looking up track title failed: ${e.runtimeType}');
    return null;
  }
}

Future<void> _undoUnfavoriteAndRemove({
  required LibraryMembership membership,
  required FavoritesController favorites,
  required RemoteRemoval receipt,
  required List<TrackId> rest,
  required int now,
  required ScaffoldMessengerState messenger,
  required String failedMessage,
}) async {
  try {
    if (receipt.oldAddedAt.isNotEmpty) {
      await membership.undoRemoteRemoval(receipt, now);
    }
    if (rest.isNotEmpty) {
      await favorites.setFavorite(rest, true);
    }
  } on Object catch (e) {
    _log.warning('undoing unfavorite and removal failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
  }
}

Future<void> _undoRemoteOnly(
  LibraryMembership membership,
  RemoteRemoval receipt,
  int now,
  ScaffoldMessengerState messenger,
  String failedMessage,
) async {
  try {
    await membership.undoRemoteRemoval(receipt, now);
  } on Object catch (e) {
    _log.warning(
      'undoing Favorites page online removal failed: ${e.runtimeType}',
    );
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
  }
}

Future<void> _commitRemote(
  LibraryMembership membership,
  RemoteRemoval receipt,
) async {
  try {
    await membership.commitRemoteRemoval(receipt);
  } on Object catch (e) {
    _log.warning('committing online library removal failed: ${e.runtimeType}');
  }
}
