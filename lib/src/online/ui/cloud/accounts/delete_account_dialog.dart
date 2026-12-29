import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';

final _log = Logger('cloud.delete_account');

Future<void> deleteAccount(
  BuildContext context,
  WidgetRef ref,
  CloudAccountView account, {

  /// Runs when the user has confirmed, before anything is written.
  VoidCallback? onConfirmed,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final CloudAccountDeleteCounts counts;
  try {
    counts = await ref.read(cloudDeleteSongCountsProvider(account.uid).future);
  } on Object catch (e) {
    _log.warning('cloud delete count failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l.libraryActionFailed);
    }
    return;
  }
  if (!context.mounted) return;
  final total = counts.total;
  final leavingCount = counts.leaving;
  final n = NumberFormat.decimalPattern(l.localeName).format(leavingCount);
  final entry = ref.read(extensionRegistryProvider).cloudSource(account.kind);
  final source = entry?.source;
  final leaving = source != null && !source.traits.scansIntoLibrary
      ? l.cloudSavedLeaving(n)
      : l.cloudLeaving(n);
  // An account without a usable source cannot be added again now.
  final retained = ref.read(cloudSourceBlockProvider(account.kind)) != null
      ? l.cloudRetainedUnsupported
      : l.cloudRetained;
  final body = total == 0
      ? l.cloudNone
      : leavingCount == 0
      ? retained
      : '$leaving. $retained';
  final safe = entry?.signOut?.kept?.call(context) ?? l.cloudSafe;
  final Widget details = switch (ref.read(localCopiesUiProvider)?.removalNote) {
    null => Text(safe),
    final note => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Builder(
          builder: (context) =>
              drawLocalCopies(
                'removalNote',
                () => note(context, account.uid),
              ) ??
              const SizedBox.shrink(),
        ),
        Text(safe),
      ],
    ),
  };
  // Resolved now: the page that owns the context may be gone afterwards.
  final signOutFailed = entry?.signOut?.failed(context);
  final signOutDone = entry?.signOut?.done?.call(context, account.name);
  final nav = Navigator.of(context);
  final route = ModalRoute.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final repository = ref.read(cloudAccountRepositoryProvider);
  bool? signedOut;

  /// True once the account is gone.
  Future<bool> remove() async {
    onConfirmed?.call();
    // The account disappears on commit. Preference pruning may still be
    // running when that update removes the form from the widget tree.
    final committed = Completer<void>();
    final subscription = container.listen(cloudAccountsProvider, (_, state) {
      if (state.hasValue &&
          !state.requireValue.any((a) => a.uid == account.uid) &&
          !committed.isCompleted) {
        committed.complete();
      }
    });
    final removal = repository
        .remove(account.uid, onSignOut: (ended) => signedOut = ended)
        .then<void>((_) {});
    var loggedFailure = false;
    void logFailure(Object e) {
      if (loggedFailure) return;
      loggedFailure = true;
      _log.warning('cloud account remove failed: ${e.runtimeType}');
    }

    unawaited(removal.catchError(logFailure));
    try {
      await Future.any([removal, committed.future]);
      return true;
    } on Object catch (e) {
      logFailure(e);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l.libraryActionFailed);
      }
      return false;
    } finally {
      subscription.close();
    }
  }

  final bool removed;
  if (signOutFailed == null) {
    if (!await confirmAction(
          context,
          title: l.cloudDeleteTitle(account.name),
          message: body,
          details: details,
          destructive: true,
          cancelLabel: l.scanSetupSheetCancel,
          confirmLabel: l.cloudDelete,
        ) ||
        !context.mounted) {
      return;
    }
    removed = await remove();
  } else {
    final busy = ValueNotifier(false);
    Future<bool>? removal;
    await showKDialog<void>(
      context,
      busy: busy,
      builder: (_) => _SignOutDeleteDialog(
        title: l.cloudDeleteTitle(account.name),
        lead: entry?.signOut?.lead?.call(context),
        message: body,
        details: details,
        cancelLabel: l.scanSetupSheetCancel,
        confirmLabel: l.cloudDelete,
        busy: busy,
        run: () => removal = remove(),
      ),
    );
    // Not the answer of the dialog: it may have closed before the removal
    // ended.
    final started = removal;
    if (started == null) return;
    removed = await started;
  }
  if (!removed) return;
  // Said even when the page is gone: only this tells how to end the session.
  // Without the source's own words (this build lacks it), a neutral line.
  final left = signOutFailed != null
      ? (signedOut != true ? signOutFailed : null)
      : (signedOut == false ? l.cloudSessionLeft : null);
  if (left != null) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(
        messenger,
        '${l.cloudDeleted(account.name)}. $left',
        // Time to read what to do.
        duration: const Duration(seconds: 10),
      );
    }
    if (nav.mounted && route?.isCurrent == true) nav.pop();
    return;
  }
  if (!nav.mounted || route?.isCurrent != true) return;
  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(
      messenger,
      [
        signOutDone ?? l.cloudDeleted(account.name),
        if (leavingCount > 0) l.cloudLeaving(n),
      ].join(' · '),
    );
  }
  nav.pop();
}

/// The delete question that stays open, busy, until the account is gone: the
/// server is asked to end the session first, which takes a moment.
class _SignOutDeleteDialog extends StatefulWidget {
  const _SignOutDeleteDialog({
    required this.title,
    required this.lead,
    required this.message,
    required this.details,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.busy,
    required this.run,
  });

  final String title;
  final String? lead;
  final String message;
  final Widget details;
  final String cancelLabel;
  final String confirmLabel;

  /// Also locks the route: Back and the scrim wait.
  final ValueNotifier<bool> busy;
  final Future<bool> Function() run;

  @override
  State<_SignOutDeleteDialog> createState() => _SignOutDeleteDialogState();
}

class _SignOutDeleteDialogState extends State<_SignOutDeleteDialog> {
  /// Longer than the sign out and the keyring take. The removal goes on after
  /// it (it may wait for a scan to stop) and its result is still shown.
  static const _longest = Duration(seconds: 10);

  Future<void> _confirm() async {
    if (widget.busy.value) return;
    setState(() => widget.busy.value = true);
    await widget.run().timeout(_longest, onTimeout: () => false);
    widget.busy.value = false;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.busy.value;
    // reuse-ok: raw-alert-dialog: the box of confirmAction, with a busy button
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.x3,
        children: [
          if (widget.lead case final lead?) Text(lead),
          KHeartText(widget.message),
          widget.details,
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        KDestructiveButton(
          busy: busy,
          onPressed: busy ? null : _confirm,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
