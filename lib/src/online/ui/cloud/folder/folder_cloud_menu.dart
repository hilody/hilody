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
import '../../../../extension/state/registry_entries.dart'
    show CloudFolderRemoveTexts;
// reuse-ok: ui-no-data: CloudAccountRepository: addLibraryFolder, undoAdd
import '../../../../library/data/cloud/cloud_account_repository.dart';
// reuse-ok: ui-no-data: maxBrowseLibraryAdd
import '../../../../library/data/cloud/browse/browse_track_writer.dart'
    show maxBrowseLibraryAdd;
// reuse-ok: ui-no-data: FolderBrowseService
import '../../../../library/data/cloud/browse/folder_browse_service.dart';
// reuse-ok: ui-no-data: walkFolderSongs
import '../../../../library/data/cloud/browse/folder_keep_walk.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/cloud/library_folder_cover.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/menus/menu_action_runner.dart';
import '../../../../library/ui/menus/keep_rows.dart';
import '../../../../library/ui/menus/menu_model.dart';
import '../../../../library/ui/menus/menu_page_presenter.dart';
import '../../../../library/ui/menus/menu_renderer.dart';
import '../../menus/online_save_flow.dart' show guardedKeepIds;
import '../cloud_kinds.dart';
import 'folder_cloud_row.dart';
import 'folder_remove_dialog.dart';

final _log = Logger('cloud.folder_menu');

/// Opens the action menu (⋮ / right-click) for a listed cloud [folder].
///
/// Folder keys come strictly from the listed [folder.id], never from typed
/// paths. Offers "Add to library" (with SnackBar Undo restoring merged child
/// folders via [CloudAccountRepository.undoAdd]), "Remove from library" (with
/// confirmation dialog), or a dimmed "Already in library (via … / whole
/// account)" row when covered by an added ancestor; under it, the extension's
/// rows for keeping the whole subtree.
Future<void> openCloudFolderMenu(
  BuildContext context, {
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required CloudFolder folder,
  required LibraryFolderCover cover,
  required List<FolderTrailEntry> trail,
  String? parentPath,
  FolderLook? look,
  bool viaKeyboard = false,
}) {
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final headerPath =
        parentPath ?? [accountName, for (final t in trail) t.name].join(' › ');
    final header = look == null
        ? MenuHeader(
            image: MenuImage.folder,
            title: folder.name,
            subtitle: headerPath,
            note: folderCountText(l10n, folder),
          )
        : MenuHeader(
            image: MenuImage.tile,
            tileIcon: look.icon,
            title: look.title,
            subtitle: look.detail,
            note: headerPath,
          );
    final removeTexts = kind.entry.folderRemoveTexts?.call(root, folder.id);
    final row = switch (cover) {
      NoCover() => MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.cloudFolderMenuAdd,
        subtitle: l10n.cloudFolderMenuAddDesc,
        action: MenuAction.run(
          (ctx) => _addFolder(
            container,
            ctx,
            accountUid: accountUid,
            folder: folder,
            trail: trail,
          ),
        ),
      ),
      InLibrary() => MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.removeFromLibrary,
        title: l10n.cloudFolderMenuRemove,
        subtitle: removeTexts?.hint ?? l10n.cloudFolderMenuRemoveDesc,
        action: MenuAction.run(
          (ctx) => _removeFolder(
            container,
            ctx,
            accountUid: accountUid,
            accountName: accountName,
            folder: folder,
            texts: removeTexts,
          ),
        ),
      ),
      InLibraryVia(:final key) => MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.cloudFolderMenuAdd,
        subtitle: key.isEmpty
            ? l10n.cloudAll
            : l10n.cloudVia(folderAncestorName(key, trail)),
        enabled: false,
      ),
    };
    final keep = await loadBrowsedKeepRows(
      container,
      l10n,
      kind: 'folder',
      key: '$accountUid:${folder.id}',
      title: folder.name,
      loadIds: guardedKeepIds(
        container,
        root,
        (accountUid, 'folder', folder.id),
        (cancel) => _keepFolder(
          container,
          root,
          cancel: cancel,
          kind: kind,
          accountUid: accountUid,
          accountName: accountName,
          folderId: folder.id,
        ),
      ),
    );
    final spec = MenuSpec(
      header: header,
      groups: [
        [row, ...keep],
      ],
    );
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}

/// Reads the whole subtree, then gives its songs rows the way play does. Null
/// when any of it failed (said here) or was cancelled: never half a folder.
Future<List<int>?> _keepFolder(
  ProviderContainer container,
  BuildContext root, {
  required CancelToken cancel,
  required CloudKind kind,
  required String accountUid,
  required String accountName,
  required String folderId,
}) async {
  final l10n = AppLocalizations.of(root);
  final messenger = ScaffoldMessenger.maybeOf(root);
  List<int>? say(String message) {
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, message);
    }
    return null;
  }

  // Listened to for the whole walk: with no page left, Riverpod pauses the
  // runner and it would miss an account switch.
  ProviderSubscription<FolderBrowseService>? service;
  try {
    service = container.listen(
      folderBrowseServiceProvider(kind.name),
      (_, _) {},
    );
    final result = await walkFolderSongs(
      service.read(),
      accountUid,
      folderId,
      max: maxBrowseLibraryAdd,
      cancel: cancel,
    );
    if (cancel.isCancelled) return null;
    switch (result) {
      case BrowseOffline():
        return say(l10n.cloudOfflineTitle);
      case BrowseFailure(:final error):
        return switch (error.kind) {
          SourceErrorKind.authFailed => say(
            l10n.cloudAccountNeedsLoginTitle(accountName),
          ),
          _ => say(l10n.libraryActionFailed),
        };
      case BrowseItems(:final value):
        if (value == null) return say(l10n.cloudFolderKeepTooManyFolders);
        if (value.isEmpty) return say(l10n.libraryNothingToPlay);
        if (value.length > maxBrowseLibraryAdd) {
          return say(l10n.cloudFolderKeepTooMany);
        }
        final ids = await container
            .read(browseTrackWriterProvider)
            .ensureTrack(accountUid, value);
        return [for (final id in ids) id.value];
    }
  } on Object catch (e) {
    _log.warning('cloud folder keep failed: ${e.runtimeType}');
    return cancel.isCancelled ? null : say(l10n.libraryActionFailed);
  } finally {
    service?.close();
  }
}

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
    final result = await repo.addLibraryFolder(
      accountUid,
      folder.id,
      displayPath: folder.name,
    );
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
  CloudFolderRemoveTexts? texts,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final confirmed = await confirmRemoveCloudFolder(
    context,
    folderName: folder.name,
    accountName: accountName,
    texts: texts,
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
