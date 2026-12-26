import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show ScaffoldMessenger, ScaffoldMessengerState;

import '../../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: types FolderReceipt, FolderAdded, AlreadyCovered
import '../../../../database/remote_library_folders.dart'
    show AlreadyCovered, FolderAdded, FolderReceipt;
// reuse-ok: ui-no-data: CloudAccountRepository: addLibraryFolder, undoAdd
import '../../../../library/data/cloud/cloud_account_repository.dart';
import '../../../../library/domain/cloud/library_folder_cover.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/menu_header.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import 'folder_cloud_row.dart';
import 'folder_remove_dialog.dart';

final _log = Logger('cloud.folder_menu');

/// Opens the action menu (⋮ / right-click) for a listed cloud [folder].
///
/// Folder keys come strictly from the listed [folder.id], never from typed
/// paths. Offers "Add to library" (with SnackBar Undo restoring merged child
/// folders via [CloudAccountRepository.undoAdd]), "Remove from library" (with
/// confirmation dialog), or a dimmed "Already in library (via … / whole
/// account)" row when covered by an added ancestor.
Future<void> openCloudFolderMenu(
  BuildContext context, {
  required String accountUid,
  required String accountName,
  required CloudFolder folder,
  required LibraryFolderCover cover,
  required List<FolderTrailEntry> trail,
  String? parentPath,
  bool viaKeyboard = false,
}) => presentMenuPage(context, (container, root) async {
  final runner = MenuActionRunner(container, root);
  final l10n = AppLocalizations.of(root);
  final headerPath =
      parentPath ?? [accountName, for (final t in trail) t.name].join(' › ');
  final header = MenuHeader(
    image: MenuImage.folder,
    title: folder.name,
    subtitle: headerPath,
    note: folderCountText(l10n, folder),
  );
  final row = switch (cover) {
    NoCover() => KMenuRow(
      icon: KIcons.addToLibrary,
      title: l10n.cloudFolderMenuAdd,
      subtitle: l10n.cloudFolderMenuAddDesc,
      onTap: () => runner.run(
        MenuAction.run(
          (ctx) => _addFolder(
            container,
            ctx,
            accountUid: accountUid,
            folder: folder,
            trail: trail,
          ),
        ),
      ),
    ),
    InLibrary() => KMenuRow(
      icon: KIcons.removeFromLibrary,
      title: l10n.cloudFolderMenuRemove,
      subtitle: l10n.cloudFolderMenuRemoveDesc,
      onTap: () => runner.run(
        MenuAction.run(
          (ctx) => _removeFolder(
            container,
            ctx,
            accountUid: accountUid,
            accountName: accountName,
            folder: folder,
          ),
        ),
      ),
    ),
    InLibraryVia(:final key) => KMenuRow(
      icon: KIcons.addToLibrary,
      title: l10n.cloudFolderMenuAdd,
      subtitle: key.isEmpty
          ? l10n.cloudAll
          : l10n.cloudVia(folderAncestorName(key, trail)),
      enabled: false,
    ),
  };
  return (
    KMenuPage(
      header: MenuHeaderView(header: header),
      groups: [
        [row],
      ],
    ),
    runner,
  );
}, viaKeyboard: viaKeyboard);

Future<void> _addFolder(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required CloudFolder folder,
  required List<FolderTrailEntry> trail,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final repo = container.read(cloudAccountRepositoryProvider);
  try {
    final result = await repo.addLibraryFolder(accountUid, folder.id);
    if (messenger == null || !messenger.mounted) return;
    switch (result) {
      case FolderAdded(:final receipt):
        showAppSnackBarOn(
          messenger,
          l10n.cloudFolderAddedScanning(folder.name),
          actionLabel: l10n.libraryMenuUndo,
          onAction: () =>
              unawaited(_undoAdd(repo, messenger, l10n, accountUid, receipt)),
        );
      case AlreadyCovered(:final byKey):
        final message = byKey.isEmpty
            ? l10n.cloudAll
            : byKey == folder.id
            ? l10n.cloudIncluded
            : l10n.cloudVia(folderAncestorName(byKey, trail));
        showAppSnackBarOn(messenger, message);
    }
  } on Object catch (e) {
    _log.warning('cloud folder add failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryActionFailed);
    }
  }
}

Future<void> _undoAdd(
  CloudAccountRepository repo,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  String accountUid,
  FolderReceipt receipt,
) async {
  try {
    final restored = await repo.undoAdd(accountUid, receipt);
    if (!restored && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.cloudFolderUndoStale);
    }
  } on Object catch (e) {
    _log.warning('cloud folder undo failed: ${e.runtimeType}');
    if (messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryActionFailed);
    }
  }
}

Future<void> _removeFolder(
  ProviderContainer container,
  BuildContext context, {
  required String accountUid,
  required String accountName,
  required CloudFolder folder,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final confirmed = await confirmRemoveCloudFolder(
    context,
    folderName: folder.name,
    accountName: accountName,
  );
  if (!confirmed) return;
  try {
    await container
        .read(cloudAccountRepositoryProvider)
        .removeLibraryFolder(accountUid, folder.id);
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.cloudFolderRemoved(folder.name));
    }
  } on Object catch (e) {
    _log.warning('cloud folder remove failed: ${e.runtimeType}');
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, l10n.libraryActionFailed);
    }
  }
}
