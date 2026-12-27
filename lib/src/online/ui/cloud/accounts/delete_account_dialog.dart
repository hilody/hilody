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
  final source = ref
      .read(extensionRegistryProvider)
      .cloudSource(account.kind)
      ?.source;
  final leaving = source != null && !source.traits.scansIntoLibrary
      ? l.cloudSubLeaving(n)
      : l.cloudLeaving(n);
  // An account without a source cannot be added again.
  final retained = source == null
      ? l.cloudRetainedUnsupported
      : l.cloudRetained;
  final body = total == 0
      ? l.cloudNone
      : leavingCount == 0
      ? retained
      : '$leaving. $retained';
  if (!await confirmAction(
        context,
        title: l.cloudDeleteTitle(account.name),
        message: body,
        details: switch (ref.read(localCopiesUiProvider)?.removalNote) {
          null => Text(l.cloudSafe),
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
              Text(l.cloudSafe),
            ],
          ),
        },
        destructive: true,
        cancelLabel: l.scanSetupSheetCancel,
        confirmLabel: l.cloudDelete,
      ) ||
      !context.mounted) {
    return;
  }
  onConfirmed?.call();
  final nav = Navigator.of(context);
  final route = ModalRoute.of(context);
  // The account disappears on commit. Preference pruning may still be
  // running when that update removes the form from the widget tree.
  final committed = Completer<void>();
  final subscription = ProviderScope.containerOf(context, listen: false).listen(
    cloudAccountsProvider,
    (_, state) {
      if (state.hasValue &&
          !state.requireValue.any((a) => a.uid == account.uid) &&
          !committed.isCompleted) {
        committed.complete();
      }
    },
  );
  final removal = ref
      .read(cloudAccountRepositoryProvider)
      .remove(account.uid)
      .then<void>((_) {});
  var loggedFailure = false;
  unawaited(
    removal.catchError((Object e) {
      if (!loggedFailure) {
        loggedFailure = true;
        _log.warning('cloud account remove failed: ${e.runtimeType}');
      }
    }),
  );
  try {
    await Future.any([removal, committed.future]);
  } on Object catch (e) {
    if (!loggedFailure) {
      loggedFailure = true;
      _log.warning('cloud account remove failed: ${e.runtimeType}');
    }
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l.libraryActionFailed);
    }
    return;
  } finally {
    subscription.close();
  }
  if (!nav.mounted || route?.isCurrent != true) return;
  if (messenger != null && messenger.mounted) {
    showAppSnackBarOn(
      messenger,
      [
        l.cloudDeleted(account.name),
        if (leavingCount > 0) l.cloudLeaving(n),
      ].join(' · '),
    );
  }
  nav.pop();
}
