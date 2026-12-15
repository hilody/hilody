import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/state/cloud/cloud_settings.dart';

class RescanActions extends ConsumerWidget {
  const RescanActions({
    super.key,
    required this.account,
    required this.status,
    required this.busy,
  });
  final CloudAccountView account;
  final CloudSyncStatus status;
  final bool busy;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final enabled =
        !busy &&
        !const {
          SyncPhase.checking,
          SyncPhase.listing,
          SyncPhase.enriching,
        }.contains(status.phase);
    return SetupCard(
      children: [
        SetupRowFrame(
          title: Text(l.cloudRescan),
          subtitle: Text(l.cloudRescanDetail),
          leading: const Icon(KIcons.rescan),
          enabled: enabled,
          onTap: !enabled
              ? null
              : () async {
                  final ask =
                      FormFactor.of(context) != FormFactor.desktop &&
                      ref.read(cloudServicesProvider).metered() &&
                      !ref.read(cloudUseMeteredDataProvider);
                  var allowMetered = false;
                  if (ask) {
                    final n = await ref.read(
                      cloudSongCountProvider(account.uid).future,
                    );
                    if (!context.mounted) return;
                    final choice = await chooseAction(
                      context,
                      title: l.cloudCell,
                      message: l.cloudCellDetail(n, account.name),
                      cancelLabel: l.cloudWifi,
                      confirmLabel: l.cloudScanNow,
                    );
                    if (!context.mounted || choice == null) return;
                    allowMetered = choice;
                  }
                  await ref
                      .read(cloudSyncProvider)
                      .fullRescan(account.uid, allowMetered: allowMetered);
                },
        ),
      ],
    );
  }
}
