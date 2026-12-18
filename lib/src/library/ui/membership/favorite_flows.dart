import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show confirmWithCheck, showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/favorites_providers.dart';
import '../../state/membership/membership_providers.dart';
import '../../state/track_search_provider.dart';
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
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = _MessengerChoice.capture(context, root);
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
    if (messenger.active case final m?) {
      showAppSnackBarOn(m, failedMessage);
    }
    return false;
  }

  if (messenger.active case final m?) {
    if (addedRemoteToLibrary) {
      showAppSnackBarOn(m, addedWithLibrary);
    } else if (fallbackToast != null) {
      showAppSnackBarOn(m, fallbackToast);
    }
  }
  return true;
}

/// Removes [ids] from Favorites, asking first when any of them is an online
/// song in the library.
///
/// - When no target is a favorited online song in the library, un-favorites
///   directly with no dialog and no new toast.
/// - Cancel writes nothing and returns `false` so callers can restore state.
/// - Confirm with "Also remove from library" off un-favorites all [ids] and
///   shows a plain toast (no Undo).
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
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = _MessengerChoice.capture(context, root);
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
    if (messenger.active case final m?) {
      showAppSnackBarOn(m, failedMessage);
    }
    return false;
  }

  var resolvedTitle = singleTitle;
  while (true) {
    final targetRemote = impact.remoteInLibrary.intersection(
      impact.favoriteRemote,
    );
    if (targetRemote.isEmpty) {
      try {
        await favorites.setFavorite(distinct, false);
      } on Object catch (e) {
        _log.warning('unfavoriting tracks failed: ${e.runtimeType}');
        if (messenger.active case final m?) {
          showAppSnackBarOn(m, failedMessage);
        }
        return false;
      }
      return true;
    }

    if (resolvedTitle == null && distinct.length == 1) {
      resolvedTitle = await _lookupTitle(scope, distinct.single);
    }
    if (!root.mounted) return false;

    final inPlaylists = _playlistsCount(impact, targetRemote);
    final dialogText = unfavoriteDialogText(
      l10n,
      total: distinct.length,
      remoteCount: targetRemote.length,
      inPlaylists: inPlaylists,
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
      final List<TrackId> removed;
      try {
        removed = await favorites.removeFavorites(distinct);
      } on Object catch (e) {
        _log.warning('unfavoriting tracks failed: ${e.runtimeType}');
        if (messenger.active case final m?) {
          showAppSnackBarOn(m, failedMessage);
        }
        return false;
      }
      if (removed.isNotEmpty) {
        if (messenger.active case final m?) {
          showAppSnackBarOn(
            m,
            unfavoritedToastText(l10n, count: removed.length),
          );
        }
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
      if (messenger.active case final m?) {
        showAppSnackBarOn(m, failedMessage);
      }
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
            if (messenger.active case final m?) {
              showAppSnackBarOn(m, failedMessage);
            }
            return false;
          }
        }

        if (receipt.oldAddedAt.isNotEmpty) {
          selection.removeAll(receipt.oldAddedAt.keys);
        }

        final totalRemoved = receipt.oldAddedAt.length + unfavoritedRest.length;
        if (totalRemoved == 0) return true;
        final activeMessenger = messenger.active;
        if (activeMessenger == null) {
          if (receipt.oldAddedAt.isNotEmpty) {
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
          activeMessenger,
          message,
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoUnfavoriteAndRemove(
              membership: membership,
              favorites: favorites,
              receipt: receipt,
              rest: unfavoritedRest,
              now: readNow(),
              messenger: messenger,
              failedMessage: undoFailedMessage,
            ),
          ),
          onClosedWithoutAction: receipt.oldAddedAt.isEmpty
              ? null
              : () => unawaited(_commitRemote(membership, receipt)),
        );
        return true;
    }
  }
}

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
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = _MessengerChoice.capture(context, root);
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
    if (messenger.active case final m?) {
      showAppSnackBarOn(m, failedMessage);
    }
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
      if (messenger.active case final m?) {
        showAppSnackBarOn(m, failedMessage);
      }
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
        final activeMessenger = messenger.active;
        if (activeMessenger == null) {
          unawaited(_commitRemote(membership, receipt));
          return RemoteUnfavoriteOutcome.removedFromLibrary;
        }
        showAppSnackBarOn(
          activeMessenger,
          unfavoritedAndRemovedToastText(l10n, count: 1, singleTitle: title),
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoRemoteOnly(
              membership,
              receipt,
              readNow(),
              messenger,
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

/// Prefers the caller's nearest [ScaffoldMessenger] (so an overlay page such as
/// Song Info shows toasts above itself, matching its other actions) and falls
/// back to the root navigator's messenger if the overlay closes.
class _MessengerChoice {
  _MessengerChoice.capture(BuildContext context, BuildContext root)
    : _local = ScaffoldMessenger.maybeOf(context),
      _root = ScaffoldMessenger.maybeOf(root);

  final ScaffoldMessengerState? _local;
  final ScaffoldMessengerState? _root;

  ScaffoldMessengerState? get active {
    if (_local != null && _local.mounted) return _local;
    if (_root != null && _root.mounted) return _root;
    return null;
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
  required _MessengerChoice messenger,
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
    if (messenger.active case final m?) {
      showAppSnackBarOn(m, failedMessage);
    }
  }
}

Future<void> _undoRemoteOnly(
  LibraryMembership membership,
  RemoteRemoval receipt,
  int now,
  _MessengerChoice messenger,
  String failedMessage,
) async {
  try {
    await membership.undoRemoteRemoval(receipt, now);
  } on Object catch (e) {
    _log.warning(
      'undoing Favorites page online removal failed: ${e.runtimeType}',
    );
    if (messenger.active case final m?) {
      showAppSnackBarOn(m, failedMessage);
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
