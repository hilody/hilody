import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../extension/state/extension_providers.dart';
import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_kinds.dart';

String syncTime(AppLocalizations l, int instant) {
  final elapsed = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(instant),
  );
  if (elapsed.inDays > 0) return l.cloudDays(elapsed.inDays);
  if (elapsed.inHours > 0) return l.cloudHours(elapsed.inHours);
  if (elapsed.inMinutes > 0) return l.cloudMinutes(elapsed.inMinutes);
  return l.cloudNow;
}

String cloudStatusText(
  AppLocalizations l,
  CloudAccountView a,
  CloudSyncStatus s, {
  required bool scans,
  int? count,
}) {
  if (s.phase == SyncPhase.needsLogin) return l.cloudLogin;
  if (s.phase == SyncPhase.failed &&
      (s.error?.loginStoreUnavailable ?? false)) {
    return l.cloudKeyringTitle;
  }
  if (!scans) {
    return s.phase == SyncPhase.failed ? l.cloudOffline : l.cloudOnline;
  }
  final format = NumberFormat.decimalPattern(l.localeName).format;
  final songs = l.cloudSongs(format(count ?? s.count ?? 0));
  final progressTotal = s.done + (s.pending ?? 0);
  final progress = '${format(s.done)} / ${format(progressTotal)}';
  final time = s.lastSyncAt ?? a.lastScanAt;
  return switch (s.phase) {
    SyncPhase.checking => l.cloudChecking,
    SyncPhase.listing =>
      '${l.cloudListing} · ${l.cloudSongs(format(s.listed))}',
    SyncPhase.enriching => '${l.cloudReading} · $progress',
    SyncPhase.enrichPaused => '${l.cloudPaused} · $progress',
    SyncPhase.waitingUnmetered => l.cloudWait(
      l.cloudSongs(format(s.pending ?? 0)),
    ),
    SyncPhase.failed => '${l.cloudOffline} · $songs',
    SyncPhase.rateLimited => l.cloudBusy,
    SyncPhase.noLibraryFolders => l.cloudNoFolders,
    _ =>
      time == null
          ? l.cloudNoFolders
          : '${l.cloudSynced(syncTime(l, time))} · $songs',
  };
}

class CloudAccountRow extends ConsumerWidget {
  const CloudAccountRow({super.key, required this.account, this.onTap});
  final CloudAccountView account;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = cloudKindOf(
      ref.watch(extensionRegistryProvider),
      account.kind,
    );
    if (kind == null) return const SizedBox.shrink();
    final status =
        ref.watch(cloudStatusProvider(account.uid)).value ??
        const CloudSyncStatus(SyncPhase.idle);
    final count = kind.traits.scansIntoLibrary
        ? ref.watch(cloudSongCountProvider(account.uid)).value
        : null;
    final scheme = Theme.of(context).colorScheme;
    final error =
        status.phase == SyncPhase.failed ||
        status.phase == SyncPhase.needsLogin;
    final ownDetail = kind.entry.accountDetail;
    final detail = ownDetail == null
        ? account.root
        : ownDetail(context, account.uid);
    return SetupRowFrame(
      leading: Icon(kind.icon),
      title: Text(account.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onTap != null && detail != null && detail.isNotEmpty)
            Text(detail),
          Text(
            cloudStatusText(
              AppLocalizations.of(context),
              account,
              status,
              scans: kind.traits.scansIntoLibrary,
              count: count,
            ),
            style: TextStyle(
              color: error ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      trailing: onTap == null ? null : const Icon(KIcons.chevronRight),
      onTap: onTap,
    );
  }
}
