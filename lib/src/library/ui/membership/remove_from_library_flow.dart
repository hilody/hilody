import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KHeartText, confirmAction, showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/membership/membership_providers.dart';
import '../../state/track_search_provider.dart';
import 'exclude_flow.dart';
import 'membership_texts.dart';

final _log = Logger('library.membership');

/// Adds online [ids] to the library immediately and shows a plain toast
/// (no Undo). Captures the container, strings, and root
/// [ScaffoldMessengerState] before the first await.
Future<void> addToLibraryAndSay(
  BuildContext context,
  Iterable<TrackId> ids, {
  int? now,
}) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = ScaffoldMessenger.maybeOf(root);
  final membership = container.read(libraryMembershipProvider);
  final addedMessage = l10n.libraryAddedToLibrary;
  final failedMessage = l10n.libraryAddToLibraryFailed;
  final timestamp = now ?? DateTime.now().millisecondsSinceEpoch;

  final RemoteAdd result;
  try {
    result = await membership.addRemote(ids, timestamp);
  } on Object catch (e) {
    _log.warning('adding tracks to library failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return;
  }

  if (result.added == 0) return;
  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(messenger, addedMessage);
  }
}

/// Confirms and removes online [ids] from the library (along with their
/// Favorites and writable-playlist entries), drops them from the active song
/// selection, and shows an Undo SnackBar. Closing the SnackBar without Undo
/// commits the removal tombstones.
Future<void> removeFromLibraryAndSay(
  BuildContext context,
  List<TrackId> ids, {
  String? singleTitle,
  String? groupName,
  int Function()? now,
}) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = ScaffoldMessenger.maybeOf(root);
  final membership = container.read(libraryMembershipProvider);
  final selection = container.read(librarySelectionProvider.notifier);
  final undoLabel = l10n.libraryMenuUndo;
  final failedMessage = l10n.libraryRemoveFailed;
  final undoFailedMessage = l10n.libraryMenuUndoFailed;
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  MembershipImpact impact;
  try {
    impact = await membership.impactOf(ids);
  } on Object catch (e) {
    _log.warning('reading library removal impact failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return;
  }

  var resolvedTitle = singleTitle;
  while (true) {
    final targets = impact.remoteInLibrary;
    if (targets.isEmpty) return;

    if (resolvedTitle == null && targets.length == 1) {
      resolvedTitle = await _lookupTitle(container, targets.single);
    }

    if (!root.mounted) return;
    final dialogText = removeFromLibraryDialogText(
      l10n,
      count: targets.length,
      favorites: impact.favoriteRemote.length,
      inPlaylists: impact.tracksInPlaylists,
      savedHeld: impact.savedHeld.length,
      singleTitle: resolvedTitle,
      groupName: groupName,
    );
    final confirmed = await confirmAction(
      root,
      title: dialogText.title,
      message: dialogText.body,
      details: dialogText.details == null
          ? null
          : KHeartText(dialogText.details!),
      confirmLabel: dialogText.confirmLabel,
      destructive: dialogText.hasLoss,
    );
    if (!confirmed) return;

    final timestamp = readNow();
    final ConfirmedRemoval<RemoteRemoval> outcome;
    try {
      outcome = await membership.removeRemoteConfirmed(
        targets,
        timestamp,
        confirmed: impact,
      );
    } on Object catch (e) {
      _log.warning(
        'removing online tracks from library failed: ${e.runtimeType}',
      );
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failedMessage);
      }
      return;
    }

    switch (outcome) {
      case RemovalImpactChanged(impact: final fresh):
        impact = fresh;
        continue;
      case RemovalApplied(:final receipt):
        if (receipt.oldAddedAt.isEmpty) return;
        selection.removeAll(receipt.oldAddedAt.keys);

        if (messenger == null || !messenger.mounted) {
          unawaited(_commitRemote(membership, receipt));
          return;
        }
        final message = removeFromLibraryDoneText(
          l10n,
          count: receipt.oldAddedAt.length,
          singleTitle: resolvedTitle,
        );
        showAppSnackBarOn(
          messenger,
          message,
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoRemote(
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
        return;
    }
  }
}

/// Confirms and applies a mixed removal: local songs move to Removed
/// (files kept) and online songs are removed from the library (and their
/// Favorites / playlists). Drops all changed songs from selection and offers
/// one Undo SnackBar.
Future<void> excludeOrRemoveAndSay(
  BuildContext context,
  Iterable<TrackId> ids, {
  int Function()? now,
}) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = ScaffoldMessenger.maybeOf(root);
  final membership = container.read(libraryMembershipProvider);
  final selection = container.read(librarySelectionProvider.notifier);
  final undoLabel = l10n.libraryMenuUndo;
  final failedMessage = l10n.libraryHideFailed;
  final undoFailedMessage = l10n.libraryMenuUndoFailed;
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  MembershipImpact impact;
  try {
    impact = await membership.impactOf(ids);
  } on Object catch (e) {
    _log.warning('reading mixed removal impact failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return;
  }

  while (true) {
    final localCount = impact.localIds.length;
    final remoteCount = impact.remoteInLibrary.length;
    if (localCount == 0 && remoteCount == 0) return;
    if (!root.mounted) return;
    if (remoteCount == 0) {
      await excludeAndSay(root, impact.localIds, now: readNow());
      return;
    }
    if (localCount == 0) {
      await removeFromLibraryAndSay(
        root,
        impact.remoteInLibrary.toList(),
        now: now,
      );
      return;
    }

    final dialogText = mixedHideDialogText(
      l10n,
      local: localCount,
      remote: remoteCount,
      favorites: impact.favoriteRemote.length,
      inPlaylists: impact.tracksInPlaylists,
      savedHeld: impact.savedHeld.length,
    );
    final confirmed = await confirmAction(
      root,
      title: dialogText.title,
      message: dialogText.localBody,
      details: Text(dialogText.remoteBody),
      confirmLabel: dialogText.confirmLabel,
      destructive: dialogText.hasLoss,
    );
    if (!confirmed) return;

    final timestamp = readNow();
    final ConfirmedRemoval<MembershipRemoval> outcome;
    try {
      outcome = await membership.excludeOrRemoveConfirmed(
        [...impact.localIds, ...impact.remoteInLibrary],
        timestamp,
        confirmed: impact,
      );
    } on Object catch (e) {
      _log.warning('mixed library removal failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failedMessage);
      }
      return;
    }

    switch (outcome) {
      case RemovalImpactChanged(impact: final fresh):
        impact = fresh;
        continue;
      case RemovalApplied(:final receipt):
        final changed = <TrackId>{
          ...receipt.local.ids,
          ...receipt.remote.oldAddedAt.keys,
        };
        if (changed.isEmpty) return;
        selection.removeAll(changed);

        if (messenger == null || !messenger.mounted) {
          if (receipt.remote.oldAddedAt.isNotEmpty) {
            unawaited(_commitRemote(membership, receipt.remote));
          }
          return;
        }
        showAppSnackBarOn(
          messenger,
          l10n.libraryHideMany(changed.length),
          actionLabel: undoLabel,
          onAction: () => unawaited(
            _undoMixed(
              membership,
              receipt,
              readNow(),
              messenger,
              undoFailedMessage,
            ),
          ),
          onClosedWithoutAction: receipt.remote.oldAddedAt.isEmpty
              ? null
              : () => unawaited(_commitRemote(membership, receipt.remote)),
        );
        return;
    }
  }
}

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

Future<void> _undoRemote(
  LibraryMembership membership,
  RemoteRemoval receipt,
  int now,
  ScaffoldMessengerState messenger,
  String failedMessage,
) async {
  try {
    await membership.undoRemoteRemoval(receipt, now);
  } on Object catch (e) {
    _log.warning('undoing online library removal failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
  }
}

Future<void> _undoMixed(
  LibraryMembership membership,
  MembershipRemoval receipt,
  int now,
  ScaffoldMessengerState messenger,
  String failedMessage,
) async {
  try {
    await membership.undoExcludeOrRemove(receipt, now);
  } on Object catch (e) {
    _log.warning('undoing mixed library removal failed: ${e.runtimeType}');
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
