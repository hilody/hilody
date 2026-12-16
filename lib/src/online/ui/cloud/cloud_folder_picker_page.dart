import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/cloud/library_folder_cover.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import 'folder_cloud_picker_source.dart';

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

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid;
    final l = AppLocalizations.of(context);
    final accounts = ref.watch(cloudAccountsProvider);
    final keys = ref.watch(cloudFoldersProvider(uid));
    final name = accounts.value?.where((a) => a.uid == uid).firstOrNull?.name;
    final storage = ref.watch(cloudStorageProvider(uid));
    if (keys.hasError || accounts.hasError || storage.hasError) {
      return KEmpty(
        icon: KIcons.warning,
        message: l.cloudLoadError,
        action: FilledButton.tonal(
          onPressed: () {
            ref.invalidate(cloudFoldersProvider(uid));
            ref.invalidate(cloudAccountsProvider);
            ref.invalidate(cloudStorageProvider(uid));
          },
          child: Text(l.scanSetupRetry),
        ),
      );
    }
    if (name == null || keys.value == null) {
      return Center(child: KProgressBar(semanticLabel: l.cloudLoading));
    }
    final source = _source ??= FolderCloudPickerSource(
      name,
      () => ref.read(cloudStorageProvider(uid).future),
      onError: (e) => ref.read(cloudSyncProvider).reportError(uid, e),
    );
    LibraryFolderCover cover(KFolderLevel level) => coverOf(
      keys.requireValue,
      level.id ?? '',
      level.trail.map((c) => c.id ?? ''),
    );
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: KLayout.readable),
          child: KFolderPickerBody(
            source: source,
            texts: KFolderPickerTexts(
              title: l.cloudPick,
              caption: l.cloudCaption(name),
              dismiss: widget.afterAdd ? l.cloudSkip : l.scanSetupSheetCancel,
              loading: l.cloudLoading,
              failed: l.cloudLoadError,
              failedDetail: l.cloudLoadDetail,
              retry: l.scanSetupRetry,
              empty: l.cloudNoChildren,
              upHint: l.scanFolderPickerUpHint,
            ),
            primaryEnabled: (level) => !_saving && cover(level) is NoCover,
            primaryLabel: (level) => switch (cover(level)) {
              NoCover() => l.cloudUse,
              InLibrary() => l.cloudIncluded,
              InLibraryVia(key: '') => l.cloudAll,
              InLibraryVia(:final key) => l.cloudVia(
                level.trail.firstWhere((c) => c.id == key).label,
              ),
            },
            onChosen: (level) async {
              if (_saving) return;
              setState(() => _saving = true);
              try {
                await ref
                    .read(cloudAccountRepositoryProvider)
                    .addLibraryFolder(uid, level.id ?? '');
                if (!context.mounted) return;
                showAppSnackBar(context, l.cloudFolderAdded(level.title));
                Navigator.pop(context);
              } catch (_) {
                if (!context.mounted) return;
                setState(() => _saving = false);
                showAppSnackBar(context, l.cloudLoadError);
              }
            },
            onDismiss: () {
              if (widget.afterAdd) showAppSnackBar(context, l.cloudSkipped);
              Navigator.pop(context);
            },
          ),
        ),
      ),
    );
  }
}
