import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: types FolderReceipt, FolderAdded, AlreadyCovered
import '../../../database/remote_library_folders.dart'
    show AlreadyCovered, FolderAdded, FolderReceipt;
import '../../../extension/state/extension_providers.dart';
// reuse-ok: ui-no-data: CloudAccountRepository: addLibraryFolder, undoAdd
import '../../../library/data/cloud/cloud_account_repository.dart';
import '../../../library/domain/cloud/library_folder_cover.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import 'cloud_kinds.dart';
import 'folder_cloud_picker_source.dart';

final _log = Logger('cloud.folder_picker');

class CloudFolderPickerPage extends ConsumerStatefulWidget {
  const CloudFolderPickerPage({
    super.key,
    required this.uid,
    this.afterAdd = false,
  });
  final String uid;
  final bool afterAdd;
  @override
  ConsumerState<CloudFolderPickerPage> createState() => _PickerState();
}

class _PickerState extends ConsumerState<CloudFolderPickerPage> {
  FolderCloudPickerSource? _source;
  bool _saving = false;
  @override
  void dispose() {
    _source?.dispose();
    super.dispose();
  }

  String _coverLabel(KFolderLevel level, String byKey) {
    for (final crumb in level.trail) {
      if (crumb.id == byKey) return crumb.label;
    }
    return byKey.split('/').where((s) => s.isNotEmpty).lastOrNull ?? byKey;
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid;
    final l = AppLocalizations.of(context);
    final dismissLabel = widget.afterAdd ? l.cloudSkip : l.scanSetupSheetCancel;
    final accounts = ref.watch(cloudAccountsProvider);
    final keys = ref.watch(cloudFoldersProvider(uid));
    final account = accounts.value?.where((a) => a.uid == uid).firstOrNull;
    final name = account?.name;
    // The whole account of such a source would show its folders by their ids.
    final songsDirectly = ref
        .watch(songsDirectlyKindsProvider)
        .contains(account?.kind);
    final storage = ref.watch(cloudStorageProvider(uid));
    final missingAccount =
        accounts.hasValue && !accounts.isLoading && name == null;
    final Widget body;
    if (keys.hasError ||
        accounts.hasError ||
        storage.hasError ||
        missingAccount) {
      body = SafeArea(
        child: KEmpty(
          icon: KIcons.warning,
          message: l.cloudLoadError,
          actions: [
            if (!missingAccount)
              KErrorAction(
                label: l.scanSetupRetry,
                onPressed: _saving
                    ? null
                    : () {
                        ref.invalidate(cloudFoldersProvider(uid));
                        ref.invalidate(cloudAccountsProvider);
                        ref.invalidate(cloudStorageProvider(uid));
                      },
              ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () {
                      if (_saving) return;
                      Navigator.of(context).maybePop();
                    },
              child: Text(dismissLabel),
            ),
          ],
        ),
      );
    } else if (name == null || keys.value == null) {
      body = Center(child: KProgressBar(semanticLabel: l.cloudLoading));
    } else {
      final container = ProviderScope.containerOf(context, listen: false);
      final source = _source ??= FolderCloudPickerSource(
        name,
        () => ref.read(cloudStorageProvider(uid).future),
        borrow: (storage) => borrowCloudStorage(container, storage),
        rootLabel: l.cloudRootFolder,
        onError: (e) => ref.read(cloudSyncProvider).reportError(uid, e),
        opensMusic: !songsDirectly,
      );
      LibraryFolderCover cover(KFolderLevel level) => coverOf(
        keys.requireValue,
        level.id ?? '',
        level.trail.map((c) => c.id ?? ''),
      );
      body = SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KLayout.readable),
            child: KFolderPickerBody(
              source: source,
              texts: KFolderPickerTexts(
                title: l.cloudPick,
                caption: l.cloudCaption(name),
                dismiss: dismissLabel,
                loading: l.cloudLoading,
                failed: l.cloudLoadError,
                failedDetail: l.cloudLoadDetail,
                retry: l.scanSetupRetry,
                empty: l.cloudNoChildren,
                upHint: l.scanFolderPickerUpHint,
              ),
              primaryEnabled: (level) =>
                  !_saving &&
                  cover(level) is NoCover &&
                  !(songsDirectly && (level.id ?? '').isEmpty),
              primaryLabel: (level) => switch (cover(level)) {
                NoCover() => l.cloudUse,
                InLibrary() => l.cloudIncluded,
                InLibraryVia(key: '') => l.cloudAll,
                InLibraryVia(:final key) => l.cloudVia(_coverLabel(level, key)),
              },
              onChosen: (level) async {
                if (_saving) return;
                final route = ModalRoute.of(context);
                final nav = Navigator.of(context);
                final messenger = ScaffoldMessenger.maybeOf(context);
                final repo = ref.read(cloudAccountRepositoryProvider);
                setState(() => _saving = true);
                try {
                  final result = await repo.addLibraryFolder(
                    uid,
                    level.id ?? '',
                    displayPath: level.title,
                  );
                  if (!mounted) return;
                  switch (result) {
                    case FolderAdded(:final receipt):
                      if (messenger != null && messenger.mounted) {
                        showAppSnackBarOn(
                          messenger,
                          l.cloudFolderAdded(level.title),
                          actionLabel: l.libraryMenuUndo,
                          onAction: () => unawaited(
                            _undoAdd(repo, messenger, l, uid, receipt),
                          ),
                        );
                      }
                      if (nav.mounted && route?.isCurrent == true) {
                        nav.pop();
                      } else {
                        setState(() => _saving = false);
                      }
                    case AlreadyCovered(:final byKey):
                      setState(() => _saving = false);
                      if (messenger != null && messenger.mounted) {
                        final message = byKey.isEmpty
                            ? l.cloudAll
                            : byKey == (level.id ?? '')
                            ? l.cloudIncluded
                            : l.cloudVia(_coverLabel(level, byKey));
                        showAppSnackBarOn(messenger, message);
                      }
                  }
                } on Object catch (e) {
                  _log.warning('add library folder failed: ${e.runtimeType}');
                  if (!mounted) return;
                  setState(() => _saving = false);
                  if (messenger != null && messenger.mounted) {
                    showAppSnackBarOn(messenger, l.cloudLoadError);
                  }
                }
              },
              onDismiss: () {
                if (_saving) return;
                // No account while the list loads: then only close the page.
                final kind = account == null
                    ? null
                    : cloudKindOf(
                        ref.read(extensionRegistryProvider),
                        account.kind,
                      );
                if (widget.afterAdd && kind != null) {
                  showAppSnackBar(
                    context,
                    l.cloudSkipped(kind.shortTitle(context)),
                  );
                }
                Navigator.pop(context);
              },
            ),
          ),
        ),
      );
    }
    return PopScope(canPop: !_saving, child: body);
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
