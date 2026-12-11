import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/scan/folder_picker_tree.dart';
import '../../../library/state/music_folders_providers.dart';
import '../../../library/state/scan/folder_candidates_provider.dart';
import '../../../library/state/scan/media_index_refresh.dart';
import 'folder_sheet_states.dart';
import 'media_store_folder_picker_source.dart';

/// Which Android folder picker: music folders to add, or sub-folders to
/// exclude (no rescan there: an unindexed sub-folder holds no song to skip).
enum FolderSheetKind { add, exclude }

/// Opens the step-by-step folder picker in a sheet and resolves to the path
/// it chose (null when dismissed). [onChosen] runs before the sheet closes
/// with the sheet's own [BuildContext]: return false to keep it open (a
/// SnackBar shown through that context sits above the sheet).
Future<String?> showFolderPickerSheet(
  BuildContext context, {
  required FolderSheetKind kind,
  required Future<bool> Function(BuildContext sheet, String path) onChosen,
}) => showKSheet<String>(
  context,
  fixedHeight: true,
  builder: (_) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: const Color(0x00000000),
      resizeToAvoidBottomInset: false,
      body: FolderPickerSheet(kind: kind, onChosen: onChosen),
    ),
  ),
);

class _ReloadSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// The picker over the folders Android's index holds. It opens at once and
/// shows the loading, no-music, failed, scanning or list state as the tree
/// provider and the shared index refresh change; the level the user stands in
/// stays. Nothing is written here: [onChosen] does it.
///
/// [KFolderPickerBody] is used instead of `showKFolderPicker` because the
/// slots (notice, banner, rescan row, open-at) change while the sheet is
/// open.
class FolderPickerSheet extends ConsumerStatefulWidget {
  const FolderPickerSheet({
    super.key,
    required this.kind,
    required this.onChosen,
  });

  final FolderSheetKind kind;
  final Future<bool> Function(BuildContext sheet, String path) onChosen;

  @override
  ConsumerState<FolderPickerSheet> createState() => _FolderPickerSheetState();
}

class _FolderPickerSheetState extends ConsumerState<FolderPickerSheet> {
  /// Refresh results at or below this run id predate the sheet and stay
  /// hidden.
  late final int _seenFrom = refreshSeenFrom(
    ref.read(mediaIndexRefreshProvider),
  );

  final _reload = _ReloadSignal();
  MediaStoreFolderPickerSource? _source;

  /// The Music suggestion is offered once per sheet: later frames never
  /// offer it again, and the picker moves there once.
  String? _offered;
  String? _openAt;
  bool _busy = false;

  bool get _add => widget.kind == FolderSheetKind.add;

  FolderPickerMode get _mode =>
      _add ? FolderPickerMode.add : FolderPickerMode.exclude;

  FolderPickerTree? get _tree => _source?.tree;

  void _rescan() => ref.read(mediaIndexRefreshProvider.notifier).run();

  void _readAgain() => ref.invalidate(audioFoldersProvider);

  @override
  void dispose() {
    _reload.dispose();
    super.dispose();
  }

  /// Hands the picker the tree [value] holds (the last one while it
  /// reloads); null while there is none.
  void _setTree(AsyncValue<FolderPickerResult> value) {
    final result = value.value;
    _source?.tree = result is FolderPickerLoaded ? result.tree : null;
  }

  /// Asks the picker to ask its source again once the frame is built, so
  /// the picker sees the new tree and [_openAt].
  void _reloadAfterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reload.ping();
      _openAt = null;
    });
  }

  Future<void> _choose(KFolderLevel level) async {
    final id = level.id;
    if (_busy || id == null || id == MediaStoreFolderPickerSource.topId) return;
    _busy = true;
    try {
      final close = await widget.onChosen(context, id);
      if (close && mounted) Navigator.of(context).pop(id);
    } finally {
      _busy = false;
    }
  }

  String _primaryLabel(AppLocalizations l10n, KFolderLevel level) {
    final tree = _tree;
    if (_add) {
      final verdict = tree?.verdict(level.id);
      return switch (verdict?.kind) {
        AddVerdictKind.alreadyRoot => l10n.scanFolderPickerAlreadyMusic,
        AddVerdictKind.insideRoot => l10n.scanFolderPickerInsideMusic,
        AddVerdictKind.containsRoot => l10n.scanFolderPickerContainsMusic(
          kFolderPickerLabelName(verdict!.rootName!),
        ),
        _ => l10n.scanFolderPickerUseThis,
      };
    }
    return _excludable(level)
        ? l10n.scanFolderPickerExcludeThis(kFolderPickerLabelName(level.title))
        : l10n.scanFolderPickerExcludeRoot;
  }

  bool _excludable(KFolderLevel level) {
    final node = level.id == null ? null : _tree?.node(level.id!);
    return node != null && node.kind == PickerNodeKind.folder && !node.excluded;
  }

  bool _primaryEnabled(KFolderLevel level) =>
      _add ? (_tree?.verdict(level.id).canAdd ?? false) : _excludable(level);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = _source ??= MediaStoreFolderPickerSource(
      mode: _mode,
      l10n: l10n,
    )..l10n = l10n;
    final async = ref.watch(folderPickerTreeProvider(_mode));
    ref.listen(folderPickerTreeProvider(_mode), (_, next) {
      _setTree(next);
      _reloadAfterFrame();
    });
    _setTree(async);
    final refresh = ref.watch(mediaIndexRefreshProvider);
    final chosen = ref.watch(musicFoldersProvider).value;
    final suggestion = _add ? ref.watch(suggestedFolderProvider).value : null;

    // A reload keeps the last tree (the level stays); an error with nothing
    // newer is a failed read.
    final FolderPickerResult? result = async.hasError && !async.isLoading
        ? const FolderPickerFailed()
        : async.value;
    final seen = _add ? seenRefreshResult(refresh, _seenFrom) : null;
    final running = _add && refresh is IndexRefreshRunning;
    final canRescan = _add && !refreshUnsupported(refresh);

    Widget? notice;
    Widget? banner;
    Widget? listEnd;

    if (running) {
      notice = const FolderSheetScanning();
    } else if (result == null ||
        (async.isLoading && result is! FolderPickerLoaded)) {
      notice = FolderSheetLoading(
        label: _add
            ? l10n.scanSetupFolderSheetLoading
            : l10n.scanSetupExclusionSheetLoading,
      );
    } else {
      switch (result) {
        case FolderPickerFailed():
          notice = FolderSheetFailed(
            title: _add
                ? l10n.scanSetupFolderListFailedTitle
                : l10n.scanSetupExclusionListFailed,
            onRetry: seen?.failed == true ? _rescan : _readAgain,
          );
        case FolderPickerNoMusic():
          notice = seen == null
              ? FolderSheetNoMusic(onRescan: canRescan ? _rescan : null)
              : seen.looked
              ? FolderSheetStillNoMusic(onRescan: _rescan)
              : seen.failed
              ? FolderSheetFailed(
                  title: l10n.scanSetupFolderListFailedTitle,
                  onRetry: _rescan,
                )
              : const FolderSheetNoMusic(onRescan: null);
        case FolderPickerLoaded(:final tree):
          if (_add) {
            if (canRescan) listEnd = FolderSheetRescanRow(onTap: _rescan);
            final found = seen?.found;
            banner = seen == null
                ? null
                : seen.failed
                ? FolderSheetRescanFailed(onRetry: _rescan)
                : seen.looked && found != null
                ? FolderSheetRescanDone(found: found)
                : null;
            // Music is suggested only after a rescan this sheet saw found
            // music and nothing is chosen yet: the picker opens there once.
            // Nothing is picked for the user.
            if (_offered == null &&
                seen?.looked == true &&
                (chosen?.isEmpty ?? false) &&
                suggestion != null &&
                tree.node(suggestion) != null) {
              _offered = suggestion;
              _openAt = suggestion;
              _reloadAfterFrame();
            }
          }
      }
    }

    return KFolderPickerBody(
      source: source,
      texts: KFolderPickerTexts(
        title: _add
            ? l10n.scanSetupFolderPickerTitle
            : l10n.scanFolderPickerExcludeTitle,
        caption: _add
            ? l10n.scanSetupFolderPickerHint
            : l10n.scanFolderPickerExcludeCaption,
        dismiss: l10n.scanSetupSheetCancel,
        loading: l10n.scanFolderPickerLoading,
        failed: l10n.scanFolderPickerFailed,
        failedDetail: l10n.scanSetupFolderListFailedBody,
        retry: l10n.scanSetupRetry,
        empty: l10n.scanFolderPickerEmpty,
        upHint: l10n.scanFolderPickerUpHint,
      ),
      primaryLabel: (level) => _primaryLabel(l10n, level),
      primaryEnabled: _primaryEnabled,
      onChosen: _choose,
      onDismiss: () => Navigator.of(context).pop(),
      openAt: _openAt,
      banner: banner,
      notice: notice == null
          ? null
          : Padding(
              padding: const EdgeInsets.all(KSpace.x6),
              child: Center(child: notice),
            ),
      listEnd: listEnd,
      reload: _reload,
    );
  }
}
