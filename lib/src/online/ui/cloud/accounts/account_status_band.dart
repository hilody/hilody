import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_kinds.dart';
import 'account_row.dart';

class AccountStatusBand extends ConsumerWidget {
  const AccountStatusBand({
    super.key,
    required this.account,
    required this.status,
  });
  final CloudAccountView account;
  final CloudSyncStatus status;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final uid = account.uid;
    final phase = status.phase;
    final scans =
        cloudKindOf(
          ref.watch(extensionRegistryProvider),
          account.kind,
        )?.traits.scansIntoLibrary ??
        false;
    if (phase == SyncPhase.needsLogin) {
      return KInlineNotice(
        icon: KIcons.lockClosed,
        tone: KInlineNoticeTone.error,
        title: l.cloudLogin,
        message: l.cloudLoginHint,
      );
    }
    if (phase == SyncPhase.failed) {
      return KInlineNotice(
        icon: KIcons.serverUnreachable,
        tone: KInlineNoticeTone.error,
        title: l.cloudOffline,
        message: l.cloudReconnect,
        actionLabel: l.scanSetupRetry,
        onAction: () {
          if (!scans) {
            retryCloudAccount(ref, uid);
          } else {
            ref.read(cloudSyncProvider).trigger(uid);
          }
        },
      );
    }
    if (!scans ||
        phase == SyncPhase.idle ||
        phase == SyncPhase.noLibraryFolders) {
      return const SizedBox.shrink();
    }
    final label = cloudStatusText(l, account, status, scans: scans);
    final running = phase == SyncPhase.enriching;
    final paused = phase == SyncPhase.enrichPaused;
    final total = status.done + (status.pending ?? 0);
    return SetupCard(
      children: [
        KInlineNotice(
          icon: KIcons.rescan,
          message: label,
          actionLabel: running
              ? l.cloudStop
              : paused
              ? l.cloudResume
              : null,
          onAction: running
              ? () => ref.read(cloudSyncProvider).pauseEnrich(uid)
              : paused
              ? () => ref.read(cloudSyncProvider).resumeEnrich(uid)
              : null,
        ),
        if (phase == SyncPhase.listing ||
            phase == SyncPhase.checking ||
            running ||
            paused)
          KProgressBar(
            semanticLabel: label,
            value: (running || paused) && total > 0
                ? status.done / total
                : null,
          ),
      ],
    );
  }
}
