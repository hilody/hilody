import '../../../../l10n/gen/app_localizations.dart';
import '../../state/cloud/cloud_account_states_impl.dart';

/// Display buckets a cloud root row can show on line 3. Selecting this enum
/// keeps progress ticks and non-visible phase changes from rebuilding the row.
enum CloudRootState { normal, listing, offline, needsLogin }

/// Projects a cloud account's sync status onto the four display buckets a
/// root row can show.
CloudRootState cloudRootState(CloudSyncStatus? status) =>
    switch (status?.phase) {
      SyncPhase.failed => CloudRootState.offline,
      SyncPhase.needsLogin => CloudRootState.needsLogin,
      SyncPhase.listing => CloudRootState.listing,
      _ => CloudRootState.normal,
    };

/// Maps a cloud account's sync status onto line 3 and the dim state of its
/// root row in Library › Folders.
({String line, bool dimmed}) cloudRootLine(
  AppLocalizations l10n,
  CloudSyncStatus? status,
  String counts,
) => cloudRootLineFor(l10n, cloudRootState(status), counts);

/// Formats line 3 and the dim state from an already-projected [CloudRootState].
({String line, bool dimmed}) cloudRootLineFor(
  AppLocalizations l10n,
  CloudRootState state,
  String counts,
) => switch (state) {
  CloudRootState.offline => (line: l10n.cloudOffline, dimmed: true),
  CloudRootState.needsLogin => (line: l10n.cloudLogin, dimmed: true),
  CloudRootState.listing => (
    line: '${l10n.cloudListing} · $counts',
    dimmed: false,
  ),
  CloudRootState.normal => (line: counts, dimmed: false),
};
