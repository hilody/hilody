import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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
  await ref.read(cloudAccountRepositoryProvider).remove(account.uid);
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
