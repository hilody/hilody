import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_kinds.dart';
import 'account_row.dart';
import 'sync_action.dart';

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
    final kind = cloudKindOf(
      ref.watch(extensionRegistryProvider),
      account.kind,
    );
    final scans = kind?.traits.scansIntoLibrary ?? false;
    if (phase == SyncPhase.needsLogin) {
      return KInlineNotice(
        icon: KIcons.lockClosed,
        tone: KInlineNoticeTone.error,
        title: l.cloudLogin,
        message: kind?.entry.needsLoginText?.call(context) ?? l.cloudLoginHint,
      );
    }
    if (phase == SyncPhase.failed) {
      // A retry of a source that cannot be used does nothing.
      final blocked = ref.watch(cloudSourceBlockProvider(account.kind)) != null;
      final keyring = status.error?.loginStoreUnavailable ?? false;
      final noAnswer = status.error?.kind == SourceErrorKind.timeout;
      return KInlineNotice(
        icon: keyring ? KIcons.lockClosed : KIcons.serverUnreachable,
        tone: KInlineNoticeTone.error,
        title: keyring
            ? l.cloudKeyringTitle
            : noAnswer
            ? l.cloudNoAnswerTitle(
                kind?.entry.shortName(context) ?? account.kind,
              )
            : l.cloudOffline,
        message: keyring
            ? '${l.cloudKeyringMessage} ${l.cloudKeyringBroken}'
            : noAnswer
            ? l.cloudNoAnswerMessage
            : kind?.entry.unreachableText?.call(context) ?? l.cloudReconnect,
        actionLabel: blocked ? null : l.scanSetupRetry,
        onAction: blocked
            ? null
            : () {
                if (!scans) {
                  retryCloudAccount(ref, uid);
                } else {
                  runSyncAction(
                    context,
                    account,
                    () => ref.read(cloudSyncProvider).trigger(uid),
                  );
                }
              },
        secondaryActionLabel: keyring && !blocked ? l.cloudSignInAgain : null,
        onSecondaryAction: keyring && !blocked
            ? () => context.push(
                // The sign-in of the source: it makes a new keyring entry.
                '${cloudKindOf(ref.read(extensionRegistryProvider), account.kind)!.accountsPath}/add',
                extra: AccountPrefill(
                  account.kind,
                  account.root ?? '',
                  account.account,
                ),
              )
            : null,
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
          onAction: running || paused
              ? () => runSyncAction(context, account, () {
                  final sync = ref.read(cloudSyncProvider);
                  return running
                      ? sync.pauseEnrich(uid)
                      : sync.resumeEnrich(uid);
                })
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
