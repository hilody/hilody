import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/info/unreadable_file.dart';
import '../../../../library/domain/scan_status.dart';
import '../../../../library/state/scan/display_volumes_provider.dart';
import '../../../../library/state/scan_providers.dart';
import '../../../../library/state/unreadable_files_provider.dart';
import '../../../../library/ui/scan/folder_display_path.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';

/// The files of one group shown at first, and added by each "show more".
const _step = 50;

/// The Music files block of Data and storage: how many files could not be
/// read, and the way to their list.
class UnreadableFilesSection extends ConsumerWidget {
  const UnreadableFilesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final files = ref.watch(unreadableFilesProvider);
    final problems = ref.watch(scanProblemsProvider);
    final count = (files.value?.length ?? 0) + problems.skipped;
    return SetupSection(
      title: Text(l.settingsDataFilesSection),
      children: [
        SetupValueRow(
          icon: KIcons.unreadableFile,
          title: Text(l.settingsUnreadableTitle),
          value: Text(
            files.hasError
                ? l.libraryLoadFailed
                : files.value == null
                ? l.settingsDataMeasuring
                : count == 0 && problems.unreachable.isNotEmpty
                ? l.settingsUnreadableFoldersCount(problems.unreachable.length)
                : l.settingsUnreadableCount(count),
          ),
          onTap: () => context.push(SettingsPaths.unreadable),
        ),
      ],
    );
  }
}

/// Data and storage › Unreadable files: the folders and files the scan could
/// not read, grouped by reason.
class UnreadableFilesPage extends ConsumerStatefulWidget {
  const UnreadableFilesPage({super.key});

  @override
  ConsumerState<UnreadableFilesPage> createState() =>
      _UnreadableFilesPageState();
}

class _UnreadableFilesPageState extends ConsumerState<UnreadableFilesPage> {
  /// How many files each group shows.
  final _shown = <UnreadableReason, int>{};

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final asyncFiles = ref.watch(unreadableFilesProvider);
    final problems = ref.watch(scanProblemsProvider);
    final status = ref.watch(scanStatusProvider).value;
    final files = asyncFiles.value;
    return SettingsScaffold(
      title: l.settingsUnreadableTitle,
      parentPath: SettingsPaths.data,
      spaced: false,
      children: [
        if (asyncFiles.hasError)
          KEmpty(
            icon: KIcons.permissionMissing,
            message: l.libraryLoadFailed,
            announce: true,
            actions: [
              KErrorAction(
                label: l.libraryRetry,
                onPressed: () => ref.invalidate(unreadableFilesProvider),
              ),
            ],
          )
        else if (files != null)
          ..._content(l, files, problems, status),
      ],
    );
  }

  List<Widget> _content(
    AppLocalizations l,
    List<UnreadableFile> files,
    ScanProblems problems,
    ScanStatus? status,
  ) {
    final volumes = ref.watch(displayVolumesProvider).value;
    String shownPath(String path) =>
        volumes == null ? path : folderDisplayPathOf(l, volumes, path);
    final count = files.length + problems.skipped;
    final empty = count == 0 && problems.unreachable.isEmpty;
    final scanning = status is ScanRunning;
    return [
      if (scanning)
        ProgressNoticeCard(
          icon: KIcons.rescan,
          title: Text(l.settingsUnreadableScanning),
          subtitle: Text(l.settingsUnreadableScanningDesc),
        )
      else if (status is ScanFailed)
        ProgressNoticeCard(
          icon: KIcons.errorCircle,
          tone: ProgressNoticeTone.error,
          title: Text(l.scanHomeFailed),
          showBar: false,
        ),
      // A running or failed scan cannot vouch for the files.
      if (empty && !scanning && status is! ScanFailed)
        KEmpty(icon: KIcons.select, message: l.settingsUnreadableNone)
      else if (!scanning)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (count > 0) Text(l.settingsUnreadableNote(count)),
              const KGap(KSpace.x2),
              FilledButton.tonalIcon(
                onPressed: () => unawaited(
                  ref.read(libraryScanCommandsProvider).rescanUnreadable(),
                ),
                icon: const Icon(KIcons.rescan),
                label: Text(l.settingsUnreadableRescan),
              ),
            ],
          ),
        ),
      if (problems.unreachable.isNotEmpty)
        ..._group(
          l,
          title: l.settingsUnreadableFolders,
          hint: l.settingsUnreadableFoldersHint,
          count: problems.unreachable.length,
          rows: [
            for (final root in problems.unreachable)
              _row(KIcons.folderOff, _nameOf(root), shownPath(root)),
          ],
        ),
      for (final (reason, title, hint) in [
        (
          UnreadableReason.broken,
          l.settingsUnreadableBroken,
          l.settingsUnreadableBrokenHint,
        ),
        (
          UnreadableReason.cover,
          l.settingsUnreadableCover,
          l.settingsUnreadableCoverHint,
        ),
        (
          UnreadableReason.transient,
          l.settingsUnreadableTransient,
          l.settingsUnreadableTransientHint,
        ),
      ])
        ..._fileGroup(
          l,
          reason,
          title: title,
          hint: hint,
          files: [
            for (final f in files)
              if (f.reason == reason) f.path,
          ],
          skipped: reason == UnreadableReason.transient ? problems.skipped : 0,
          shownPath: shownPath,
        ),
    ];
  }

  List<Widget> _fileGroup(
    AppLocalizations l,
    UnreadableReason reason, {
    required String title,
    required String hint,
    required List<String> files,
    required int skipped,
    required String Function(String) shownPath,
  }) {
    if (files.isEmpty && skipped == 0) return const [];
    final shown = _shown[reason] ?? _step;
    final left = files.length - shown;
    return _group(
      l,
      title: title,
      hint: hint,
      count: files.length + skipped,
      rows: [
        for (final path in files.take(shown))
          _row(
            KIcons.unreadableFile,
            _nameOf(path),
            shownPath(path.substring(0, path.lastIndexOf('/'))),
          ),
        if (left > 0)
          SetupAddRow(
            icon: KIcons.add,
            label: Text(l.settingsUnreadableMore(left)),
            onTap: () => setState(() => _shown[reason] = shown + _step),
          ),
        if (skipped > 0)
          SetupNote(child: Text(l.settingsUnreadableSkipped(skipped))),
      ],
    );
  }

  /// A heading and its [rows] as children of the page's own list, so a long
  /// group builds only the rows on screen.
  List<Widget> _group(
    AppLocalizations l, {
    required String title,
    required String hint,
    required int count,
    required List<Widget> rows,
  }) {
    final number = l.settingsUnreadableGroup(title, count);
    return [
      const KGap(SettingsScaffold.blockGap),
      SetupSection(
        title: Text(number),
        hint: hint,
        hintTooltip: l.settingsSectionHintTooltip(title),
        card: false,
        children: const [],
      ),
      for (final (i, row) in rows.indexed)
        _Slice(first: i == 0, last: i == rows.length - 1, child: row),
    ];
  }

  Widget _row(IconData icon, String name, String folder) => SetupRowFrame(
    leading: Icon(icon),
    title: Text(name),
    subtitle: Text(folder),
  );
}

String _nameOf(String path) => path.substring(path.lastIndexOf('/') + 1);

/// One row's share of a settings card.
class _Slice extends StatelessWidget {
  const _Slice({required this.first, required this.last, required this.child});

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final corner = KRadius.lg.topLeft;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.vertical(
        top: first ? corner : Radius.zero,
        bottom: last ? corner : Radius.zero,
      ),
      clipBehavior: Clip.antiAlias,
      child: SetupRowSlot(first: first, last: last, child: child),
    );
  }
}
