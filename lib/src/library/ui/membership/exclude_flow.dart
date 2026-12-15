import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/membership/membership_providers.dart';

final _log = Logger('library.membership');

/// Excludes local [ids] from the library immediately (no confirmation),
/// drops them from the active song selection, and shows a SnackBar with
/// "Undo". When [singleTitle] is set and exactly one song is excluded, the
/// toast names that song; otherwise it shows the count.
///
/// Captures the container, strings, and root [ScaffoldMessengerState] before
/// the first await so the toast and its Undo action outlive the menu.
Future<void> excludeAndSay(
  BuildContext context,
  Iterable<TrackId> ids, {
  String? singleTitle,
  int? now,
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
  final timestamp = now ?? DateTime.now().millisecondsSinceEpoch;

  final Exclusion receipt;
  try {
    receipt = await membership.exclude(ids, timestamp);
  } on Object catch (e, s) {
    _log.warning('excluding tracks failed', e, s);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
    return;
  }

  if (receipt.ids.isEmpty) return;
  selection.removeAll(receipt.ids);

  if (messenger == null || !messenger.mounted) return;
  final message = singleTitle != null && receipt.ids.length == 1
      ? l10n.libraryHideOne(singleTitle)
      : l10n.libraryHideMany(receipt.ids.length);
  showAppSnackBarOn(
    messenger,
    message,
    actionLabel: undoLabel,
    onAction: () => unawaited(
      _undoExclusion(membership, receipt, messenger, undoFailedMessage),
    ),
  );
}

Future<void> _undoExclusion(
  LibraryMembership membership,
  Exclusion receipt,
  ScaffoldMessengerState messenger,
  String failedMessage,
) async {
  try {
    await membership.undoExclusion(receipt);
  } on Object catch (e, s) {
    _log.warning('undoing track exclusion failed', e, s);
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, failedMessage);
    }
  }
}
