import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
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

/// Adds a music folder the way the platform chooses it: the system folder
/// dialog (Linux), the step-by-step picker over the folders MediaStore found
/// (Android, one folder per opening) or Files (iOS). A
/// refusal is a snackbar naming the folder. In [SetupMode.settings] a folder
/// that was added starts a background rescan and says so (from the step
/// picker the snackbar names the folder; there is no Undo for an add).
Future<void> addMusicFolders(
  BuildContext context,
  WidgetRef ref, {
  SetupMode mode = SetupMode.firstRun,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final MusicFolderEditor editor;
  final LibraryScanCommands scan;
  try {
    editor = ref.read(musicFolderEditorProvider);
    scan = ref.read(libraryScanCommandsProvider);
  } on Object catch (e, st) {
    _log.warning('choosing a music folder failed', e, st);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.scanSetupLoadFailed);
    }
    return;
  }
  await _pickAndApply(
    context,
    ref,
    mode: mode,
    kind: FolderSheetKind.add,
    logLabel: 'choosing a music folder failed',
    apply: (path, {required fromCatalog}) async {
      final result = await editor.addFolder(path, fromCatalog: fromCatalog);
      return (result is FolderAdded, addRefusal(l10n, path, result));
    },
    // From the step picker the snackbar names the folder; the system dialog
    // keeps the plain "rescanning" one.
    settingsNotice: (paths, {required fromCatalog}) {
      if (!fromCatalog) {
        if (messenger != null && messenger.mounted) {
          _noticeRescanning(scan, messenger, l10n);
        } else {
          rescanInBackground(scan);
        }
        return;
      }
      rescanInBackground(scan);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(
          messenger,
          l10n.settingsLibraryAddedRescanning(baseName(paths.last)),
        );
      }
    },
  );
}

/// Excludes a sub-folder of the chosen music folders, picked the same way. In
/// [SetupMode.settings] an exclusion that was added starts a background
/// rescan and says so; from the Android picker the snackbar names the folder
/// and offers Undo.
Future<void> addExclusions(
  BuildContext context,
  WidgetRef ref, {
  SetupMode mode = SetupMode.firstRun,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final MusicFolderEditor editor;
  final LibraryScanCommands scan;
  final List<MusicFolder> folders;
  try {
    editor = ref.read(musicFolderEditorProvider);
    scan = ref.read(libraryScanCommandsProvider);
    folders = ref.read(musicFoldersProvider).value ?? const <MusicFolder>[];
  } on Object catch (e, st) {
    _log.warning('choosing an excluded folder failed', e, st);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.scanSetupLoadFailed);
    }
    return;
  }
  if (folders.isEmpty) return;
  await _pickAndApply(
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
    settingsNotice: (paths, {required fromCatalog}) {
      final target = fromCatalog ? _exclusionTarget(folders, paths.last) : null;
      if (target == null) {
        if (messenger != null && messenger.mounted) {
          _noticeRescanning(scan, messenger, l10n);
        } else {
          rescanInBackground(scan);
        }
        return;
      }
      rescanInBackground(scan);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(
          messenger,
          l10n.settingsLibraryExcludedRescanning(baseName(paths.last)),
          actionLabel: l10n.settingsLibraryExcludedUndo,
          onAction: () async {
            final ok = await editor.includeFolder(target.owner, target.key);
            if (!ok && messenger.mounted) {
              showAppSnackBarOn(messenger, l10n.scanSetupWriteFailed);
            }
          },
        );
      }
    },
  );
}

/// The music folder that holds the excluded [path] (the deepest one) and the
/// folder key the editor stored it under; null when none holds it.
({MusicFolder owner, String key})? _exclusionTarget(
  List<MusicFolder> folders,
  String path,
) {
  final normal = normalizeRootPath(path);
  MusicFolder? best;
  for (final f in folders) {
    final root = normalizeRootPath(f.root);
    if (normal != root &&
        isPathInside(normal, root) &&
        (best == null || root.length > normalizeRootPath(best.root).length)) {
      best = f;
    }
  }
  if (best == null) return null;
  return (
    owner: best,
    key: normal.substring(normalizeRootPath(best.root).length + 1),
  );
}

void _noticeRescanning(
  LibraryScanCommands scan,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
) {
  rescanInBackground(scan);
  showAppSnackBarOn(messenger, l10n.settingsLibraryRescanning);
}

/// Picks a folder (the step picker over the MediaStore folders, or the system
/// dialog), hands it to [apply] and shows its refusal. [apply] returns whether
/// the change was made and the refusal message, if any. `fromCatalog` is
/// decided here once: a path from the MediaStore picker is already a folder
/// and canonical, a path from the dialog is not and the editor must check it.
///
/// The Android picker applies the pick before it closes, so a write failure
/// is a snackbar above the open picker and the picker stays. The picker's
/// future ends after a write still running at dismissal, so [settingsNotice]
/// and the rescan see every change. After the
/// change, in [SetupMode.settings] [settingsNotice] runs (default: a
/// background rescan and its snackbar).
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
  void Function(List<String> changed, {required bool fromCatalog})?
  settingsNotice,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final LibraryScanCommands scan;
  final LocalAudioCatalog catalog;
  try {
    scan = ref.read(libraryScanCommandsProvider);
    catalog = ref.read(localAudioCatalogProvider);
  } on Object catch (e, st) {
    _log.warning(logLabel, e, st);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.scanSetupLoadFailed);
    }
    return;
  }
  final fromCatalog = catalog.folderChoice == FolderChoice.mediaStoreSheet;
  final changed = <String>[];

  Future<bool> applyOne(
    String path,
    ScaffoldMessengerState? Function() target,
  ) async {
    try {
      final (done, message) = await apply(path, fromCatalog: fromCatalog);
      if (done) changed.add(path);
      final host = target();
      if (message != null && host != null && host.mounted) {
        showAppSnackBarOn(host, message);
      }
      return done;
    } on Object catch (e, st) {
      _log.warning(logLabel, e, st);
      final host = target();
      if (host != null && host.mounted) {
        showAppSnackBarOn(host, l10n.scanSetupWriteFailed);
      }
      return false;
    }
  }

  final List<String> paths;
  try {
    switch (catalog.folderChoice) {
      case FolderChoice.mediaStoreSheet:
        await showFolderPickerSheet(
          context,
          kind: kind,
          // A write that ends after the sheet was dismissed reports on the
          // page, the sheet's own messenger is gone by then.
          onChosen: (sheet, path) => applyOne(
            path,
            () => sheet.mounted ? ScaffoldMessenger.maybeOf(sheet) : messenger,
          ),
        );
        paths = const [];
      case FolderChoice.systemDialog:
      case FolderChoice.filesDialog:
        final pick = kind == FolderSheetKind.add
            ? catalog.pickMusicFolder
            : catalog.pickFolder;
        paths = [?await pick(initialDirectory: initialDirectory)];
    }
  } on Object catch (e, st) {
    _log.warning(logLabel, e, st);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.scanSetupLoadFailed);
    }
    return;
  }
  for (final path in paths) {
    await applyOne(path, () => messenger);
  }
  if (changed.isNotEmpty && mode == SetupMode.settings) {
    if (settingsNotice != null) {
      settingsNotice(changed, fromCatalog: fromCatalog);
    } else if (messenger != null && messenger.mounted) {
      _noticeRescanning(scan, messenger, l10n);
    } else {
      rescanInBackground(scan);
    }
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
