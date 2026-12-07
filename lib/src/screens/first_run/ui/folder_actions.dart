import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/music_folder.dart';
import '../../../library/domain/scan_status.dart';
import '../../../library/state/music_folders_providers.dart';
import '../../../library/state/scan/music_folder_editor.dart';
import '../../../library/state/scan/music_folder_editor_provider.dart';
import '../../../library/state/scan_providers.dart';
import '../../../platform/domain/local_audio_catalog.dart';
import '../../../platform/state/local_audio_catalog_provider.dart';
import 'folder_picker_sheet.dart';
import 'setup_mode.dart';
import '../../../foundation/path/posix_path.dart';

final _log = Logger('screens.first_run');

String baseName(String path) {
  final trimmed = path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;
  final name = trimmed.substring(trimmed.lastIndexOf('/') + 1);
  // `/` has no last segment: name the path itself.
  return name.isEmpty ? path : name;
}

/// [picked] without the paths that lie inside another picked path, parents
/// first, so the result does not depend on the order the user tapped.
List<String> topLevelPicks(Iterable<String> picked) {
  final sorted = picked.toList()..sort((a, b) => a.length - b.length);
  final kept = <String>[];
  for (final path in sorted) {
    if (!kept.any((k) => isPathInside(path, k))) kept.add(path);
  }
  return kept;
}

/// The message for a refused or failed add, or null when it worked.
String? addRefusal(AppLocalizations l10n, String path, AddFolderResult r) {
  final folder = baseName(path);
  return switch (r) {
    FolderAdded() => null,
    FolderAlreadyChosen() => l10n.scanSetupRefusedAlreadyChosen(folder),
    FolderTooBroad() => l10n.scanSetupRefusedTooBroad(folder),
    FolderNotADirectory() => l10n.scanSetupRefusedNotFolder(folder),
    FolderInsideExisting(:final root) => l10n.scanSetupRefusedInside(
      folder,
      baseName(root),
    ),
    FolderContainsExisting(:final root) => l10n.scanSetupRefusedContains(
      folder,
      baseName(root),
    ),
    FolderWriteFailed() => l10n.scanSetupWriteFailed,
  };
}

/// The message for a refused or failed exclusion, or null when it worked.
String? excludeRefusal(
  AppLocalizations l10n,
  String path,
  ExcludeFolderResult r,
) => switch (r) {
  ExcludeFolderResult.excluded => null,
  ExcludeFolderResult.outsideFolder => l10n.scanSetupRefusedOutside(
    baseName(path),
  ),
  ExcludeFolderResult.alreadyExcluded => l10n.scanSetupRefusedAlreadyExcluded(
    baseName(path),
  ),
  ExcludeFolderResult.writeFailed => l10n.scanSetupWriteFailed,
};

/// Adds music folders the way the platform chooses them: the system folder
/// dialog (Linux), a multi-select sheet of the folders MediaStore found
/// (Android) or the one possible folder (iOS). Every refusal is a snackbar naming the folder. In
/// [SetupMode.settings] a folder that was added starts a background rescan
/// and says so.
Future<void> addMusicFolders(
  BuildContext context,
  WidgetRef ref, {
  SetupMode mode = SetupMode.firstRun,
}) {
  final l10n = AppLocalizations.of(context);
  final editor = ref.read(musicFolderEditorProvider);
  return _pickAndApply(
    context,
    ref,
    mode: mode,
    kind: FolderSheetKind.add,
    logLabel: 'choosing a music folder failed',
    apply: (path, {required fromCatalog}) async {
      final result = await editor.addFolder(path, fromCatalog: fromCatalog);
      return (result is FolderAdded, addRefusal(l10n, path, result));
    },
  );
}

/// Excludes sub-folders of the chosen music folders, picked the same way. In
/// [SetupMode.settings] an exclusion that was added starts a background
/// rescan and says so.
Future<void> addExclusions(
  BuildContext context,
  WidgetRef ref, {
  SetupMode mode = SetupMode.firstRun,
}) {
  final l10n = AppLocalizations.of(context);
  final editor = ref.read(musicFolderEditorProvider);
  final folders = ref.read(musicFoldersProvider).value ?? const <MusicFolder>[];
  if (folders.isEmpty) return Future.value();
  return _pickAndApply(
    context,
    ref,
    mode: mode,
    kind: FolderSheetKind.exclude,
    initialDirectory: folders.first.root,
    logLabel: 'choosing an excluded folder failed',
    apply: (path, {required fromCatalog}) async {
      final result = await editor.excludeInAnyFolder(
        folders,
        path,
        fromCatalog: fromCatalog,
      );
      return (
        result == ExcludeFolderResult.excluded,
        excludeRefusal(l10n, path, result),
      );
    },
  );
}

/// Picks folders (a sheet of the MediaStore folders or the system dialog),
/// hands each to [apply] and shows its refusal. [apply] returns whether the
/// change was made and the refusal message, if any. `fromCatalog` is decided
/// here once: a path from the MediaStore sheet is already a folder and
/// canonical, a path from the dialog is not and the editor must check it.
Future<void> _pickAndApply(
  BuildContext context,
  WidgetRef ref, {
  required SetupMode mode,
  required FolderSheetKind kind,
  required String logLabel,
  required Future<(bool, String?)> Function(
    String path, {
    required bool fromCatalog,
  })
  apply,
  String? initialDirectory,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final scan = ref.read(libraryScanCommandsProvider);
  final catalog = ref.read(localAudioCatalogProvider);
  final fromCatalog = catalog.folderChoice == FolderChoice.mediaStoreSheet;
  final List<String> paths;
  try {
    switch (catalog.folderChoice) {
      case FolderChoice.mediaStoreSheet:
        paths = await _pickFromSheet(context, kind);
      case FolderChoice.systemDialog:
        paths = [?await catalog.pickFolder(initialDirectory: initialDirectory)];
      case FolderChoice.fixedFolder when kind == FolderSheetKind.add:
        // Brings the one music folder back after it was removed.
        paths = [?await catalog.suggestedMusicFolder()];
      case FolderChoice.fixedFolder:
        throw UnsupportedError('no way to pick a sub-folder here');
    }
  } on Object catch (e, st) {
    _log.warning(logLabel, e, st);
    if (context.mounted) showAppSnackBar(context, l10n.scanSetupLoadFailed);
    return;
  }
  var changed = false;
  for (final path in paths) {
    final (done, message) = await apply(path, fromCatalog: fromCatalog);
    changed |= done;
    if (message != null && context.mounted) showAppSnackBar(context, message);
  }
  if (changed && mode == SetupMode.settings) {
    rescanInBackground(scan);
    showAppSnackBarOn(messenger, l10n.settingsLibraryRescanning);
  }
}

/// Asks for a scan without waiting for it: a request that fails is logged, the
/// scan status carries the outcome.
///
/// Takes the commands, not a `WidgetRef`: read them with
/// `ref.read(libraryScanCommandsProvider)` before any await or toast, because
/// a widget ref throws once its page is gone.
void rescanInBackground(LibraryScanCommands commands) {
  unawaited(
    commands.rescan().catchError((Object e, StackTrace st) {
      _log.warning('rescan after a folder change failed', e, st);
    }),
  );
}

/// Settings: removes [folder] after asking, then rescans in the background.
/// The last folder cannot go (a notice says why); a missing [songs] count
/// makes the question skip the number. Nothing is removed when the user
/// cancels.
Future<void> removeMusicFolderChecked(
  BuildContext context,
  WidgetRef ref,
  MusicFolder folder, {
  int? songs,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final folders = ref.read(musicFoldersProvider).value ?? const <MusicFolder>[];
  final editor = ref.read(musicFolderEditorProvider);
  final scan = ref.read(libraryScanCommandsProvider);
  if (folders.length <= 1) {
    await showKDialog<void>(
      context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.settingsLibraryLastFolderTitle),
        content: Text(l10n.settingsLibraryLastFolderBody(folder.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.settingsLibraryGotIt),
          ),
        ],
      ),
    );
    return;
  }
  final ok = await confirmAction(
    context,
    title: l10n.settingsLibraryRemoveFolderTitle(folder.name),
    message: songs == null
        ? l10n.settingsLibraryRemoveFolderBody
        : l10n.settingsLibraryRemoveFolderBodyCount(songs),
    confirmLabel: l10n.settingsLibraryRemoveFolderConfirm,
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  final removed = await editor.removeFolder(folder);
  if (!removed) {
    showAppSnackBarOn(messenger, l10n.scanSetupWriteFailed);
    return;
  }
  rescanInBackground(scan);
  showAppSnackBarOn(
    messenger,
    songs == null
        ? l10n.settingsLibraryFolderRemoved(folder.name)
        : l10n.settingsLibraryFolderRemovedCount(folder.name, songs),
  );
}

/// Opens the folder sheet at once (it loads its own list) and returns the
/// picked paths, without the ones inside another picked path.
Future<List<String>> _pickFromSheet(
  BuildContext context,
  FolderSheetKind kind,
) async {
  final picked = await showKSheet<Set<String>>(
    context,
    builder: (_) => FolderPickerSheet(kind: kind),
  );
  return topLevelPicks(picked ?? const <String>{});
}
