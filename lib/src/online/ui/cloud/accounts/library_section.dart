import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_folder_picker_page.dart';
import '../cloud_kinds.dart';
import '../folder/folder_remove_dialog.dart';
import 'account_row.dart';

final _log = Logger('cloud.library_section');

/// Library folders scanned for a folder-based cloud account (WebDAV).
///
/// Mirrors the Settings › Music folders card: each added folder renders as a
/// [SetupPathRow] with a remove cross (`×`), the root folder (`''`) renders as
/// a single whole-account row, and [SetupAddRow] opens the shared folder
/// picker.
class CloudLibrarySection extends ConsumerStatefulWidget {
  const CloudLibrarySection({
    super.key,
    required this.account,
    required this.kind,
    required this.status,
    required this.busy,
    this.setupPath,
  });

  final CloudAccountView account;
  final CloudKind kind;
  final CloudSyncStatus status;
  final bool busy;
  final String? setupPath;

  @override
  ConsumerState<CloudLibrarySection> createState() =>
      _CloudLibrarySectionState();
}

class _CloudLibrarySectionState extends ConsumerState<CloudLibrarySection> {
  bool _removing = false;

  void _add() {
    if (widget.busy || _removing) return;
    final welcome = widget.setupPath;
    if (welcome != null) {
      context.push(
        welcome,
        extra: CloudFolderPickerPage(uid: widget.account.uid),
      );
    } else {
      context.push(
        '${widget.kind.accountsPath}/${Uri.encodeComponent(widget.account.uid)}/folder',
      );
    }
  }

  Future<void> _remove(RemoteLibraryFolder folder, String label) async {
    if (widget.busy || _removing) return;
    final uid = widget.account.uid;
    final accountName = widget.account.name;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final repo = ref.read(cloudAccountRepositoryProvider);
    setState(() => _removing = true);
    try {
      final confirmed = await confirmRemoveCloudFolder(
        context,
        folderName: label,
        accountName: accountName,
        texts: widget.kind.entry.folderRemoveTexts?.call(
          context,
          folder.folderKey,
        ),
      );
      if (!confirmed || !mounted || widget.account.uid != uid) return;
      await repo.removeLibraryFolder(uid, folder.folderKey);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l.cloudFolderRemoved(label));
      }
    } on Object catch (e) {
      _log.warning('cloud library folder remove failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l.libraryActionFailed);
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  String? _subtitle(
    AppLocalizations l,
    AsyncValue<List<RemoteLibraryFolder>> folders,
    int? count,
  ) {
    final status = widget.status;
    if (status.phase == SyncPhase.noLibraryFolders) return null;
    if (status.phase == SyncPhase.idle) {
      final list = folders.value;
      final time = status.lastSyncAt ?? widget.account.lastScanAt;
      if (list == null || list.isEmpty || time == null) return null;
    }
    final progressPhase =
        status.phase == SyncPhase.enriching ||
        status.phase == SyncPhase.enrichPaused;
    return cloudStatusText(
      l,
      widget.account,
      status,
      scans: true,
      count: progressPhase ? null : count,
    );
  }

  SetupPathRow _row(AppLocalizations l, RemoteLibraryFolder folder) {
    final whole = folder.folderKey.isEmpty;
    final raw = folder.displayPath.isNotEmpty
        ? folder.displayPath
        : folder.folderKey;
    // A source with `songsDirectlyInFolder` stores a name, `/` and all.
    final segments = widget.kind.traits.songsDirectlyInFolder
        ? [raw]
        : raw.split('/').where((s) => s.isNotEmpty).toList();
    final own = whole
        ? null
        : widget.kind.entry.folderRow?.call(context, folder.folderKey, raw);
    final title =
        own?.title ??
        (whole || segments.isEmpty ? l.cloudWholeAccount : segments.last);
    final path =
        own?.detail ??
        (whole || segments.isEmpty
            ? '${widget.account.name} › /'
            : [widget.account.name, ...segments].join(' › '));
    final removeName = whole || segments.isEmpty ? widget.account.name : title;
    return SetupPathRow(
      key: ValueKey(folder.folderKey),
      icon: own?.icon ?? (whole ? KIcons.cloud : KIcons.folders),
      title: Text(title),
      path: Text(path),
      removeTooltip: l.cloudFolderRemoveTooltip(title),
      onRemove: widget.busy || _removing
          ? null
          : () => _remove(folder, removeName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.account.uid;
    final l = AppLocalizations.of(context);
    ref.listen(cloudLibraryFoldersProvider(uid), (prev, next) {
      if (next.hasError && prev?.hasError != true) {
        _log.warning(
          'cloud library folders failed to load: ${next.error.runtimeType}',
        );
      }
    });
    final folders = ref.watch(cloudLibraryFoldersProvider(uid));
    final count = ref.watch(cloudSongCountProvider(uid)).value;
    final subtitle = _subtitle(l, folders, count);
    return SetupSection(
      title: Text(l.navLibrary),
      subtitle: subtitle == null ? null : Text(subtitle),
      children: [
        ...folders.when(
          loading: () => [
            SetupNote(
              child: Center(
                child: KFolderPickerLoading.spinner(
                  semanticLabel: l.cloudLoading,
                ),
              ),
            ),
          ],
          error: (_, _) => [
            SetupNote(
              child: Row(
                children: [
                  Expanded(child: Text(l.scanSetupLoadFailed)),
                  KErrorAction(
                    label: l.scanSetupRetry,
                    onPressed: () =>
                        ref.invalidate(cloudLibraryFoldersProvider(uid)),
                  ),
                ],
              ),
            ),
          ],
          data: (list) => list.isEmpty
              ? [
                  SetupNote(
                    child: Text(
                      widget.kind.entry.libraryEmptyText?.call(context) ??
                          l.cloudLibraryEmpty(widget.kind.shortTitle(context)),
                    ),
                  ),
                ]
              : [for (final folder in list) _row(l, folder)],
        ),
        ...widget.kind.entry.libraryAddRows?.call(context, ref, uid) ??
            [
              SetupAddRow(
                icon: KIcons.folderAdd,
                label: Text(l.scanSetupAddFolder),
                onTap: widget.busy || _removing ? null : _add,
              ),
            ],
      ],
    );
  }
}
