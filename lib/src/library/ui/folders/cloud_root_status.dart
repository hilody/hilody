import '../../../../l10n/gen/app_localizations.dart';
import '../../state/cloud/cloud_account_states_impl.dart';

/// Maps a cloud account's sync status onto line 3 and the dim state of its
/// root row in Library › Folders.
({String line, bool dimmed}) cloudRootLine(
  AppLocalizations l10n,
  CloudSyncStatus? status,
  String counts,
) => switch (status?.phase) {
  SyncPhase.failed => (line: l10n.cloudOffline, dimmed: true),
  SyncPhase.needsLogin => (line: l10n.cloudLogin, dimmed: true),
  SyncPhase.listing => (line: '${l10n.cloudListing} · $counts', dimmed: false),
  _ => (line: counts, dimmed: false),
};
