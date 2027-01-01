import '../../../../../foundation/undo_break.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../backup/domain/backup_extras.dart';
import '../../../../../backup/domain/backup_format.dart';
import '../../../../../backup/domain/backup_guides.dart';
import '../../../../../backup/domain/backup_import.dart';
import '../../../../../backup/state/backup_import_provider.dart';
import '../../../../../backup/state/backup_work_provider.dart';
import '../../../../../foundation/format/date_text.dart';
import '../../../../../foundation/format/size_text.dart';
import '../../../../../library/ui/leave_page.dart';
import '../../../settings_routes.dart';
import '../../settings_scaffold.dart';
import 'backup_guides_dialog.dart';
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
  bool _useSettings = true;
  bool _useGuides = false;

  /// The guides of the last summary shown: cleaning them again at every tap
  /// would stall.
  (BackupSummary, BackupGuides)? _guides;

  BackupGuides _guidesOf(BackupSummary summary) {
    if (_guides case (final of, final guides) when identical(of, summary)) {
      return guides;
    }
    final guides = BackupGuides.from(summary.guideLines);
    _guides = (summary, guides);
    return guides;
  }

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
      // Another file: the boxes of the last one say nothing about it.
      if (next is BackupImportReading) {
        _useSettings = true;
        _useGuides = false;
      }
      if (next is BackupImportIdle) {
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
        BackupImportFinished(:final result, :final summary, :final extras) =>
          _result(l, result, summary, extras),
      },
    );
  }

  Widget _rejected(AppLocalizations l, BackupFileError error) {
    final (title, message) = switch (error) {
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
      if (summary.editedSongs > 0)
        (KIcons.edit, l.settingsImportEditedSongs, summary.editedSongs),
      if (summary.rows[BackupPart.customCovers] case final int covers)
        (KIcons.image, l.settingsImportCovers, covers),
    ];
  }

  /// What came in with this import.
  String _added(
    AppLocalizations l,
    BackupImportCounts counts,
    BackupExtras extras,
  ) {
    return [
      if (counts.playlists > 0) l.settingsImportDonePlaylists(counts.playlists),
      if (counts.favorites > 0) l.settingsImportDoneFavorites(counts.favorites),
      if (counts.plays > 0) l.settingsImportDonePlays(counts.plays),
      if (counts.songSettings > 0) l.settingsImportDoneEdits,
      if (extras.covers > 0) l.settingsImportDoneCovers(extras.covers),
      if (extras.settings > 0) l.settingsImportDoneSettings,
      if (extras.guides > 0) l.settingsImportDoneGuides,
    ].join(', ');
  }

  /// The two boxes, for what the file has.
  List<Widget> _choices(AppLocalizations l, BackupSummary summary) {
    final hasSettings = (summary.rows[BackupPart.settings] ?? 0) > 0;
    final guides = _guidesOf(summary);
    if (!hasSettings && guides.isEmpty) return const [];
    return [
      SetupSection(
        title: Text(l.settingsImportChooseMore),
        children: [
          SetupChoices(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasSettings)
                  SelectionRow(
                    multi: true,
                    title: Text(l.settingsImportUseSettings),
                    subtitle: Text(l.settingsImportUseSettingsDesc),
                    selected: _useSettings,
                    onTap: () => setState(() => _useSettings = !_useSettings),
                  ),
                if (!guides.isEmpty)
                  SelectionRow(
                    multi: true,
                    title: Text(l.settingsImportGuides),
                    subtitle: Text(_guidesSummary(l, guides)),
                    selected: _useGuides,
                    onTap: () => setState(() => _useGuides = !_useGuides),
                  ),
              ],
            ),
          ),
          if (!guides.isEmpty)
            MergeSemantics(
              child: Semantics(
                button: true,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.eye),
                  title: Text(l.settingsImportView),
                  trailing: const Icon(KIcons.chevronRight),
                  onTap: () => unawaited(showBackupGuides(context, guides)),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  String _guidesSummary(AppLocalizations l, BackupGuides guides) {
    final prompts = guides.ownPrompts.length;
    final holds = [
      // Said apart: it takes effect in the next chat.
      if (guides.instructions != null) l.settingsImportGuidesInstructions,
      if (prompts > 0) l.settingsImportGuidesPrompts(prompts),
      if (guides.skills.isNotEmpty)
        l.settingsImportGuidesSkills(guides.skills.length),
    ].join(', ');
    return '$holds. ${l.settingsImportGuidesTrust}';
  }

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
      ..._choices(l, summary),
      _caption(
        [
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
            onPressed: exporting
                ? null
                : () => unawaited(
                    _import.run(
                      useSettings: _useSettings,
                      useGuides: _useGuides,
                    ),
                  ),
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
    BackupExtras extras,
  ) {
    final invalid = summary.dropped + result.invalid + extras.invalid;
    final whole =
        result.unmatched == 0 &&
        result.waiting == 0 &&
        invalid == 0 &&
        extras.coversNoPlaylist == 0 &&
        !extras.leftOut &&
        extras.toAdd.isEmpty;
    final failedParts = [
      for (final part in BackupExtraPart.values)
        if (extras.failed.contains(part))
          switch (part) {
            BackupExtraPart.covers => l.settingsImportPartCovers,
            BackupExtraPart.settings => l.settingsImportPartSettings,
            BackupExtraPart.guides => l.settingsImportPartGuides,
          },
    ];
    final problems = [
      if (result.status == BackupImportStatus.partial)
        l.settingsImportPartialDesc,
      if (failedParts.isNotEmpty)
        l.settingsImportFailedParts(failedParts.join(', ')),
      if (extras.coversWaiting > 0)
        l.settingsImportCoversWaiting(extras.coversWaiting),
    ];
    final partial = problems.isNotEmpty;
    final nothing =
        !partial &&
        result.status == BackupImportStatus.nothingNew &&
        extras.added == 0;
    final (title, message) = partial
        ? (l.settingsImportPartial, problems.join('. '))
        : nothing
        ? (l.settingsImportNothing, whole ? l.settingsImportNothingDesc : null)
        : (l.settingsImportDone, _added(l, result.counts, extras));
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
            if (result.waiting > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.clock),
                title: Text(l.settingsImportPending(result.waiting)),
                // Pictures do not wait, so an empty list is not the end.
                subtitle: Text(
                  extras.coversWaiting > 0 && undoBreak != 14
                      ? l.settingsImportPendingDesc
                      : l.settingsImportPendingKeepFile,
                ),
              ),
            if (invalid > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.info),
                title: Text(l.settingsImportInvalid(invalid)),
                subtitle: Text(l.settingsImportInvalidDesc),
              ),
            if (extras.coversNoPlaylist > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.info),
                title: Text(
                  l.settingsImportCoversNoPlaylist(extras.coversNoPlaylist),
                ),
              ),
            if (!extras.toAdd.isEmpty)
              SetupRowFrame(
                leading: const Icon(KIcons.add),
                title: Text(l.settingsImportToAdd),
                subtitle: Text(_toAdd(l, extras.toAdd)),
              ),
          ],
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(
          onPressed: _back,
          child: Text(l.settingsBackupDone),
        ),
      ),
    ];
  }

  /// One line per kind, each name quoted.
  String _toAdd(AppLocalizations l, BackupToAdd toAdd) {
    String names(BackupNames names) {
      final quoted = names.first.map((n) => '"$n"').join(', ');
      return names.more == 0
          ? quoted
          : l.settingsImportMoreNames(quoted, names.more);
    }

    return [
      for (final (list, line) in [
        (toAdd.accounts, l.settingsImportToAddAccounts),
        (toAdd.plugins, l.settingsImportToAddPlugins),
        (toAdd.skins, l.settingsImportToAddSkins),
        (toAdd.skills, l.settingsImportToAddSkills),
        (toAdd.repos, l.settingsImportToAddRepos),
        (toAdd.readingPlugin, l.settingsImportToAddReading),
        (toAdd.translationService, l.settingsImportToAddTranslation),
      ])
        if (!list.isEmpty) line(names(list)),
    ].join('\n');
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
