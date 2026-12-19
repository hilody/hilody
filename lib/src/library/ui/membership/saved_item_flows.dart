import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KHeartText, confirmAction, showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/membership/saved_items.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/membership/membership_providers.dart';
import 'membership_texts.dart';

final _log = Logger('library.membership');

/// Runs [write] to save an online album or playlist to the library and shows a
/// plain toast describing the result. On failure, logs the exception type only
/// and shows the add-failed toast.
///
/// Captures strings and the root [ScaffoldMessengerState] before the first
/// await so the toast still shows after menus close.
Future<SavedItemSave?> saveItemAndSay(
  BuildContext context,
  Future<SavedItemSave> Function() write, {
  String? name,
  bool paged = false,
  int cap = 1000,
}) async {
  final l10n = AppLocalizations.of(context);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = ScaffoldMessenger.maybeOf(root);
  final failedMessage = l10n.libraryAddToLibraryFailed;

  final SavedItemSave result;
  try {
    result = await write();
  } on Object catch (e) {
    _log.warning('saving collection to library failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return null;
  }

  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(
      messenger,
      saveItemToastText(l10n, result, name: name, paged: paged, cap: cap),
    );
  }
  return result;
}

/// Un-saves [ref] (a remote album or playlist) from the library.
///
/// - When no unheld songs leave the library (`impact.leaving == 0`), un-saves
///   immediately without a confirmation dialog.
/// - When one or more unheld songs would leave (`impact.leaving > 0`), asks via
///   [confirmAction] with a normal (non-destructive) confirm button, showing
///   the stay note only when some live songs remain (`leaving < total`).
/// - When [SavedItems.unsave] returns `null` (already un-saved), shows nothing.
/// - Otherwise drops removed songs from active selection and shows an Undo
///   SnackBar whose close commits the tombstone.
///
/// Captures the container, strings, and root [ScaffoldMessengerState] before
/// the first await. Returns `true` when an un-save receipt was applied.
Future<bool> unsaveItemAndSay(
  BuildContext context,
  SavedRef ref, {
  required String name,
  int Function()? now,
  ProviderContainer? container,
}) async {
  final l10n = AppLocalizations.of(context);
  final scope = container ?? ProviderScope.containerOf(context, listen: false);
  final root =
      Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
  final messenger = ScaffoldMessenger.maybeOf(root);
  final savedItems = scope.read(savedItemsProvider);
  final selection = scope.read(librarySelectionProvider.notifier);
  final undoLabel = l10n.libraryMenuUndo;
  final failedMessage = l10n.libraryRemoveFailed;
  final undoFailedMessage = l10n.libraryMenuUndoFailed;
  final doneMessage = l10n.libraryRemovedOne(name);
  int readNow() => now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  final UnsaveImpact impact;
  try {
    impact = await savedItems.unsaveImpact(ref);
  } on Object catch (e) {
    _log.warning('reading unsave impact failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return false;
  }

  if (impact.leaving > 0) {
    if (!root.mounted) return false;
    final dialogText = unsaveDialogText(
      l10n,
      count: impact.leaving,
      name: name,
      showStayNote: impact.leaving < impact.total,
    );
    final confirmed = await confirmAction(
      root,
      title: dialogText.title,
      message: dialogText.body,
      details: dialogText.details == null
          ? null
          : KHeartText(dialogText.details!),
      confirmLabel: dialogText.confirmLabel,
      destructive: false,
    );
    if (!confirmed) return false;
  }

  final Unsave? receipt;
  try {
    receipt = await savedItems.unsave(ref, readNow());
  } on Object catch (e) {
    _log.warning('unsaving collection failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return false;
  }

  if (receipt == null) return false;
  final applied = receipt;
  if (applied.oldAddedAt.isNotEmpty) {
    selection.removeAll(applied.oldAddedAt.keys);
  }

  if (messenger == null || !messenger.mounted) {
    unawaited(_commitUnsave(savedItems, applied));
    return true;
  }
  showAppSnackBarOn(
    messenger,
    doneMessage,
    actionLabel: undoLabel,
    onAction: () => unawaited(
      _undoUnsave(savedItems, applied, readNow(), messenger, undoFailedMessage),
    ),
    onClosedWithoutAction: () => unawaited(_commitUnsave(savedItems, applied)),
  );
  return true;
}

Future<void> _undoUnsave(
  SavedItems savedItems,
  Unsave receipt,
  int now,
  ScaffoldMessengerState messenger,
  String failedMessage,
) async {
  try {
    await savedItems.undoUnsave(receipt, now);
  } on Object catch (e) {
    _log.warning('undoing collection unsave failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
  }
}

Future<void> _commitUnsave(SavedItems savedItems, Unsave receipt) async {
  try {
    await savedItems.commitUnsave(receipt);
  } on Object catch (e) {
    _log.warning('committing collection unsave failed: ${e.runtimeType}');
  }
}
