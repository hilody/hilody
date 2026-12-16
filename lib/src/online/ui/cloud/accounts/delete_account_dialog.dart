import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';

Future<void> deleteAccount(
  BuildContext context,
  WidgetRef ref,
  CloudAccountView account,
) async {
  final l = AppLocalizations.of(context);
  final count = await ref.read(cloudSongCountProvider(account.uid).future);
  if (!context.mounted) return;
  final n = NumberFormat.decimalPattern(l.localeName).format(count);
  final leaving = account.kind == 'subsonic'
      ? l.cloudSubLeaving(n)
      : l.cloudLeaving(n);
  final body = count == 0 ? l.cloudNone : '$leaving. ${l.cloudRetained}';
  if (!await confirmAction(
        context,
        title: l.cloudDeleteTitle(account.name),
        message: body,
        details: Text(l.cloudSafe),
        destructive: true,
        cancelLabel: l.scanSetupSheetCancel,
        confirmLabel: l.cloudDelete,
      ) ||
      !context.mounted) {
    return;
  }
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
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
  try {
    await Future.any([
      ref.read(cloudAccountRepositoryProvider).remove(account.uid),
      committed.future,
    ]);
  } catch (_) {
    if (messenger.mounted) showAppSnackBarOn(messenger, l.libraryActionFailed);
    return;
  } finally {
    subscription.close();
  }
  if (!nav.mounted || route?.isCurrent != true) return;
  showAppSnackBarOn(
    messenger,
    [
      l.cloudDeleted(account.name),
      if (count > 0) l.cloudLeaving(n),
    ].join(' · '),
  );
  nav.pop();
}
