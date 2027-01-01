import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../backup/domain/backup_format.dart';
import '../../../../../backup/domain/backup_import.dart';
import '../../../../../backup/state/backup_import_provider.dart';
import '../../../../../backup/state/backup_work_provider.dart';
import '../../../../../foundation/format/date_text.dart';
import '../../../../../foundation/format/size_text.dart';
import '../../../../../foundation/undo_break.dart';
import '../../../../../library/ui/leave_page.dart';
import '../../../settings_routes.dart';
import '../../settings_scaffold.dart';
import 'pick_backup.dart';

/// Import from a file: what the picked file holds, then how the one import of
/// the app is going. Nothing is written before the button; leaving the page
/// does not stop an import.
class BackupImportPage extends ConsumerStatefulWidget {
  const BackupImportPage({super.key});

  @override
  ConsumerState<BackupImportPage> createState() => _BackupImportPageState();
}

class _BackupImportPageState extends ConsumerState<BackupImportPage> {
  late final BackupImportNotifier _import;

  @override
  void initState() {
    super.initState();
    _import = ref.read(backupImportProvider.notifier);
  }

  @override
  void dispose() {
    // A file not imported, and an ending seen here, are dropped.
    unawaited(Future.microtask(_import.discard));
    super.dispose();
  }

  void _back() => SettingsScaffold.back(context, ref, SettingsPaths.data);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // The page before this one is destroyed after its closing animation and
    // drops the file then, maybe under a page opened meanwhile.
    ref.listen(backupImportProvider, (_, next) {
      if (next is BackupImportIdle && undoBreak != 58) {
        leavePageWhenShown(context, fallback: SettingsPaths.data);
      }
    });
    return SettingsScaffold(
      title: l.settingsImport,
      parentPath: SettingsPaths.data,
      children: switch (ref.watch(backupImportProvider)) {
        // On the way out.
        BackupImportIdle() => const [],
        BackupImportReading(:final name) => [
          ProgressNoticeCard(
            leading: const KSpinner(),
            title: Text(l.settingsImportReading),
            subtitle: Text(name),
            actions: [
              TextButton(onPressed: _back, child: Text(l.settingsBackupCancel)),
            ],
          ),
        ],
        BackupImportRunning() => [
          ProgressNoticeCard(
            leading: const KSpinner(),
            title: Text(l.settingsImportRunning),
            subtitle: Text(l.settingsImportKeepUsing),
          ),
        ],
        BackupImportRejected(:final error) => [_rejected(l, error)],
        final BackupImportReady ready => _preview(l, ready),
        BackupImportFinished(:final result, :final summary) => _result(
          l,
          result,
          summary,
        ),
      },
    );
  }

  Widget _rejected(AppLocalizations l, BackupFileError error) {
    final shown = undoBreak == 52
        ? BackupFileError.values[(error.index + 1) %
              BackupFileError.values.length]
        : error;
    final (title, message) = switch (shown) {
      BackupFileError.damaged => (
        l.settingsImportDamagedTitle,
        l.settingsImportDamaged,
      ),
      BackupFileError.newer => (
        l.settingsImportNewerTitle,
        l.settingsImportNewer,
      ),
      BackupFileError.tooLarge => (
        l.settingsImportTooLargeTitle,
        l.settingsImportTooLarge,
      ),
      BackupFileError.unreadable => (
        l.settingsImportUnreadableTitle,
        l.settingsImportUnreadable,
      ),
      BackupFileError.notBackup => (
        l.settingsImportNotBackupTitle,
        l.settingsImportNotBackup,
      ),
      BackupFileError.noDialog => (
        l.settingsImportNoDialogTitle,
        l.settingsImportNoDialog,
      ),
    };
    return KEmpty(
      icon: KIcons.errorCircle,
      title: title,
      message: message,
      announce: true,
      action: FilledButton(
        onPressed: () => unawaited(pickBackup(context, ref)),
        child: Text(l.settingsImportChooseOther),
      ),
    );
  }

  /// What the file holds that this app imports; what is not in the file is left
  /// out.
  List<(IconData, String, int)> _holds(
    AppLocalizations l,
    BackupSummary summary,
  ) {
    final playlists = summary.userPlaylists;
    final plays = summary.rows[BackupPart.plays] ?? 0;
    return [
      if (playlists > 0)
        (KIcons.playlists, l.settingsImportPlaylists, playlists),
      if (summary.favorites > 0)
        (KIcons.heart, l.settingsImportFavorites, summary.favorites),
      if (plays > 0) (KIcons.history, l.settingsImportPlays, plays),
    ];
  }

  /// What came in with this import.
  String _added(AppLocalizations l, BackupImportCounts counts) {
    return [
      if (counts.playlists > 0) l.settingsImportDonePlaylists(counts.playlists),
      if (counts.favorites > 0) l.settingsImportDoneFavorites(counts.favorites),
      if (counts.plays > 0) l.settingsImportDonePlays(counts.plays),
    ].join(', ');
  }

  /// A file can hold edits and settings; this app does not take them yet.
  bool _skipsParts(BackupSummary summary) =>
      summary.choices.contains(BackupChoice.edits) ||
      summary.choices.contains(BackupChoice.settings);

  List<Widget> _preview(AppLocalizations l, BackupImportReady ready) {
    final summary = ready.summary;
    final holds = _holds(l, summary);
    final exporting = ref.watch(backupWorkProvider) == BackupWork.export;
    final number = NumberFormat.decimalPattern(l.localeName);
    final created = summary.createdAt;
    return [
      if (ready.failed)
        KInlineNotice(
          icon: KIcons.errorCircle,
          tone: KInlineNoticeTone.error,
          message: l.settingsImportFailed,
        ),
      // Says that the reading ended.
      Semantics(
        liveRegion: true,
        child: SetupCard(
          children: [
            SetupRowFrame(
              leading: const Icon(KIcons.fileImport),
              title: Text(ready.name),
              subtitle: Text(
                [
                  if (created != null)
                    l.settingsImportCreated(
                      dayText(DateTime.fromMillisecondsSinceEpoch(created)),
                    ),
                  formatBytes(ready.bytes, l.localeName),
                ].join(' · '),
              ),
            ),
          ],
        ),
      ),
      if (holds.isNotEmpty)
        SetupSection(
          title: Text(l.settingsImportHolds),
          children: [
            for (final (icon, name, count) in holds)
              SetupRowFrame(
                leading: Icon(icon),
                title: Text(name),
                sharedTrailing: true,
                trailing: Text(number.format(count)),
              ),
          ],
        ),
      _caption(
        [
          if (_skipsParts(summary)) l.settingsImportSkippedParts,
          l.settingsImportNote,
          if (exporting) l.settingsImportWaitExport,
        ].join(' '),
      ),
      OverflowBar(
        alignment: MainAxisAlignment.end,
        overflowAlignment: OverflowBarAlignment.end,
        spacing: KSpace.x2,
        overflowSpacing: KSpace.x2,
        children: [
          TextButton(onPressed: _back, child: Text(l.settingsBackupCancel)),
          FilledButton(
            onPressed: exporting ? null : () => unawaited(_import.run()),
            child: Text(l.settingsImportStart),
          ),
        ],
      ),
    ];
  }

  List<Widget> _result(
    AppLocalizations l,
    BackupImportResult result,
    BackupSummary summary,
  ) {
    final invalid = summary.dropped + result.invalid;
    final whole = result.unmatched == 0 && invalid == 0;
    final partial = result.status == BackupImportStatus.partial;
    final (title, message) = switch (result.status) {
      BackupImportStatus.partial => (
        l.settingsImportPartial,
        l.settingsImportPartialDesc,
      ),
      BackupImportStatus.nothingNew => (
        l.settingsImportNothing,
        whole && !_skipsParts(summary) ? l.settingsImportNothingDesc : null,
      ),
      _ => (l.settingsImportDone, _added(l, result.counts)),
    };
    return [
      Semantics(
        liveRegion: true,
        child: SetupCard(
          children: [
            SetupRowFrame(
              leading: Icon(partial ? KIcons.warning : KIcons.select),
              title: Text(title),
              subtitle: message == null || message.isEmpty
                  ? null
                  : Text(message),
            ),
            if (result.unmatched > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.clock),
                title: Text(l.settingsImportUnmatched(result.unmatched)),
                subtitle: Text(l.settingsImportUnmatchedDesc),
              ),
            if (invalid > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.info),
                title: Text(l.settingsImportInvalid(invalid)),
                subtitle: Text(l.settingsImportInvalidDesc),
              ),
          ],
        ),
      ),
      if (_skipsParts(summary)) _caption(l.settingsImportSkippedParts),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(
          onPressed: _back,
          child: Text(l.settingsBackupDone),
        ),
      ),
    ];
  }

  Widget _caption(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
