import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/scan/folder_picker_tree.dart';
import '../../../library/state/scan/media_index_refresh.dart';
import 'folder_sheet_states.dart';

/// What the Android folder picker shows around its list for one state of the
/// tree read and of the shared index refresh.
class FolderPickerSlots {
  const FolderPickerSlots({this.notice, this.banner, this.listEnd});

  /// Replaces the rows (loading, failed, no music, scanning).
  final Widget? notice;

  /// Above the rows: how the last rescan this sheet saw ended.
  final Widget? banner;

  /// After the rows: the Quét lại row.
  final Widget? listEnd;
}

/// Maps the tree read [async] and the index [refresh] to the slots of the
/// picker. A reload keeps the last tree (the level stays); an error with
/// nothing newer is a failed read. [seenFrom] hides refresh results older than
/// the sheet.
FolderPickerSlots folderPickerSlots({
  required AppLocalizations l10n,
  required bool add,
  required AsyncValue<FolderPickerResult> async,
  required IndexRefreshState refresh,
  required int seenFrom,
  required VoidCallback rescan,
  required VoidCallback readAgain,
}) {
  final FolderPickerResult? result = async.hasError && !async.isLoading
      ? const FolderPickerFailed()
      : async.value;
  final seen = add ? seenRefreshResult(refresh, seenFrom) : null;
  final canRescan = add && !refreshUnsupported(refresh);

  if (add && refresh is IndexRefreshRunning) {
    return const FolderPickerSlots(notice: FolderSheetScanning());
  }
  if (result == null || (async.isLoading && result is! FolderPickerLoaded)) {
    return FolderPickerSlots(
      notice: FolderSheetLoading(
        label: add
            ? l10n.scanSetupFolderSheetLoading
            : l10n.scanSetupExclusionSheetLoading,
      ),
    );
  }
  switch (result) {
    case FolderPickerFailed():
      return FolderPickerSlots(
        notice: FolderSheetFailed(
          title: add
              ? l10n.scanSetupFolderListFailedTitle
              : l10n.scanSetupExclusionListFailed,
          onRetry: seen?.failed == true ? rescan : readAgain,
        ),
      );
    case FolderPickerNoMusic():
      return FolderPickerSlots(
        notice: seen == null
            ? FolderSheetNoMusic(onRescan: canRescan ? rescan : null)
            : seen.looked
            ? FolderSheetStillNoMusic(onRescan: rescan)
            : seen.failed
            ? FolderSheetFailed(
                title: l10n.scanSetupFolderListFailedTitle,
                onRetry: rescan,
              )
            : const FolderSheetNoMusic(onRescan: null),
      );
    case FolderPickerLoaded():
      if (!add) return const FolderPickerSlots();
      final found = seen?.found;
      return FolderPickerSlots(
        listEnd: canRescan ? FolderSheetRescanRow(onTap: rescan) : null,
        banner: seen == null
            ? null
            : seen.failed
            ? FolderSheetRescanFailed(onRetry: rescan)
            : seen.looked && found != null
            ? FolderSheetRescanDone(found: found)
            : null,
      );
  }
}

/// Every word of the picker; [KFolderPickerTexts.levelLabel] reads the level
/// aloud as "{name}, in {folders above}".
KFolderPickerTexts folderPickerTexts(
  AppLocalizations l10n, {
  required bool add,
}) => KFolderPickerTexts(
  title: add
      ? l10n.scanSetupFolderPickerTitle
      : l10n.scanFolderPickerExcludeTitle,
  caption: add
      ? l10n.scanSetupFolderPickerHint
      : l10n.scanFolderPickerExcludeCaption,
  dismiss: l10n.scanSetupSheetCancel,
  loading: l10n.scanFolderPickerLoading,
  failed: l10n.scanFolderPickerFailed,
  failedDetail: l10n.scanSetupFolderListFailedBody,
  retry: l10n.scanSetupRetry,
  empty: l10n.scanFolderPickerEmpty,
  upHint: l10n.scanFolderPickerUpHint,
  levelLabel: (level) => level.trail.isEmpty
      ? level.title
      : l10n.scanFolderPickerLevelLabel(
          level.title,
          level.trail.map((c) => c.label).join(', '),
        ),
);

/// Label of the primary button for the open [level] of [tree].
String folderPickerPrimaryLabel(
  AppLocalizations l10n,
  bool add,
  FolderPickerTree? tree,
  KFolderLevel level,
) {
  if (add) {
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
  return _excludable(tree, level)
      ? l10n.scanFolderPickerExcludeThis(kFolderPickerLabelName(level.title))
      : l10n.scanFolderPickerExcludeRoot;
}

bool folderPickerPrimaryEnabled(
  bool add,
  FolderPickerTree? tree,
  KFolderLevel level,
) => add ? (tree?.verdict(level.id).canAdd ?? false) : _excludable(tree, level);

bool _excludable(FolderPickerTree? tree, KFolderLevel level) {
  final node = level.id == null ? null : tree?.node(level.id!);
  return node != null && node.kind == PickerNodeKind.folder && !node.excluded;
}
