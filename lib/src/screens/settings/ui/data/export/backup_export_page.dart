import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../backup/domain/backup_format.dart';
import '../../../../../backup/state/backup_export_provider.dart';
import '../../../../../foundation/format/size_text.dart';
import '../../../../../platform/domain/document_picker.dart';
import '../../../settings_routes.dart';
import '../../settings_scaffold.dart';

/// Export to a file: what to put in it, then how the one export of the app
/// is going. Leaving the page does not stop it.
class BackupExportPage extends ConsumerStatefulWidget {
  const BackupExportPage({super.key});

  @override
  ConsumerState<BackupExportPage> createState() => _BackupExportPageState();
}

class _BackupExportPageState extends ConsumerState<BackupExportPage> {
  final _choices = {...BackupChoice.values};
  late final BackupExportNotifier _export;

  @override
  void initState() {
    super.initState();
    _export = ref.read(backupExportProvider.notifier);
  }

  @override
  void dispose() {
    // An ending seen here is not shown again; one that comes later is.
    unawaited(Future.microtask(_export.reset));
    super.dispose();
  }

  void _toggle(BackupChoice choice) => setState(() {
    if (!_choices.remove(choice)) _choices.add(choice);
  });

  void _start(AppLocalizations l) => unawaited(
    ref
        .read(backupExportProvider.notifier)
        .start(
          {..._choices},
          filter: const DocumentFilter(
            label: 'ZIP',
            extensions: ['zip'],
            mimeTypes: ['application/zip'],
          ),
          confirmReplace: (name) async =>
              mounted &&
              await confirmAction(
                context,
                title: l.playlistM3uReplaceTitle(name),
                confirmLabel: l.m3uExportReplace,
                destructive: true,
              ),
        ),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final state = ref.watch(backupExportProvider);
    // A running export only ends on the form when it was cancelled.
    ref.listen(backupExportProvider, (previous, next) {
      if (previous is BackupExportRunning && next is BackupExportIdle) {
        showAppSnackBar(context, l.settingsBackupCancelled);
      }
    });
    return SettingsScaffold(
      title: l.settingsBackupExport,
      parentPath: SettingsPaths.data,
      children: switch (state) {
        BackupExportRunning(:final cancellable) => [
          _Progress(cancellable: cancellable),
        ],
        BackupExportSaved(:final name, :final bytes, :final dropped) => [
          KEmpty(
            icon: KIcons.select,
            title: l.settingsBackupSaved,
            message: [
              '$name · ${formatBytes(bytes, l.localeName)}',
              if (dropped > 0) l.settingsBackupDropped(dropped),
            ].join('\n'),
            announce: true,
            action: FilledButton(
              onPressed: () {
                ref.read(backupExportProvider.notifier).reset();
                SettingsScaffold.back(context, ref, SettingsPaths.data);
              },
              child: Text(l.settingsBackupDone),
            ),
          ),
        ],
        BackupExportFailed(:final error, :final file) => [
          KInlineNotice(
            icon: KIcons.errorCircle,
            tone: KInlineNoticeTone.error,
            message: switch (error) {
              BackupExportError.failed => l.settingsBackupError,
              BackupExportError.write => l.settingsBackupWriteError,
              BackupExportError.noSpace => l.settingsBackupSpaceError,
              BackupExportError.broken => l.settingsBackupBrokenError(file!),
              BackupExportError.tooLarge => l.settingsBackupTooLargeError,
            },
          ),
          ..._form(l),
        ],
        BackupExportIdle() => _form(l),
      },
    );
  }

  List<Widget> _form(AppLocalizations l) {
    final counts = ref.watch(backupCountsProvider);
    String count(String Function(BackupCounts) text) => counts.when(
      data: text,
      error: (_, _) => l.settingsBackupCountFailed,
      loading: () => l.settingsDataMeasuring,
    );
    Widget box(BackupChoice choice, String title, String detail) =>
        SelectionRow(
          multi: true,
          title: Text(title),
          subtitle: Text(detail),
          selected: _choices.contains(choice),
          onTap: () => _toggle(choice),
        );
    final theme = Theme.of(context);
    final start = FilledButton(
      onPressed: _choices.isEmpty ? null : () => _start(l),
      child: Text(l.settingsBackupStart),
    );
    return [
      SetupSection(
        title: Text(l.settingsBackupChoose),
        children: [
          // Picked rows next to each other read as one block.
          SetupChoices(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                box(
                  BackupChoice.playlists,
                  l.settingsBackupPlaylists,
                  count(
                    (c) => l.settingsBackupPlaylistsCount(
                      c.playlists,
                      c.favorites,
                      c.savedItems,
                      c.libraryTracks,
                    ),
                  ),
                ),
                box(
                  BackupChoice.history,
                  l.settingsBackupHistory,
                  count((c) => l.settingsBackupHistoryCount(c.plays)),
                ),
                box(
                  BackupChoice.edits,
                  l.settingsBackupEdits,
                  l.settingsBackupEditsDesc,
                ),
              ],
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
        child: Text(
          [
            if (_choices.isNotEmpty) l.settingsBackupContents,
            l.settingsBackupNoAudio,
          ].join(' '),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      // The full width of a phone; at the end of the column in a window.
      if (FormFactor.of(context) == FormFactor.mobile)
        start
      else
        Align(alignment: AlignmentDirectional.centerEnd, child: start),
    ];
  }
}

class _Progress extends ConsumerWidget {
  const _Progress({required this.cancellable});

  final bool cancellable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return SetupCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.x3,
            children: [
              Row(
                spacing: KSpace.x4,
                children: [
                  KSpinner(label: l.settingsBackupRunning),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.settingsBackupRunning, style: text.titleSmall),
                          Text(l.settingsBackupWriting, style: text.bodyMedium),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const KProgressBar(),
              if (cancellable)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: ref.read(backupExportProvider.notifier).cancel,
                    child: Text(l.settingsBackupCancel),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
