import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/scan/folder_picker_tree.dart';
import '../../../library/state/music_folders_providers.dart';
import '../../../library/state/scan/folder_candidates_provider.dart';
import '../../../library/state/scan/media_index_refresh.dart';
import 'folder_picker_slots.dart';
import 'folder_sheet_states.dart';
import 'media_store_folder_picker_source.dart';

/// Which Android folder picker: music folders to add, or sub-folders to
/// exclude (no rescan there: an unindexed sub-folder holds no song to skip).
enum FolderSheetKind { add, exclude }

/// Opens the step-by-step folder picker in a sheet and resolves to the path
/// it chose (null when dismissed). [onChosen] runs before the sheet closes
/// with the sheet's own [BuildContext]: return false to keep it open (a
/// SnackBar shown through that context sits above the sheet). A write still
/// running when the sheet is dismissed is awaited before this returns.
Future<String?> showFolderPickerSheet(
  BuildContext context, {
  required FolderSheetKind kind,
  required Future<bool> Function(BuildContext sheet, String path) onChosen,
}) => showKFolderPickerFrame(
  context,
  onChosen: (sheet, level) => onChosen(sheet, level.id!),
  builder: (_, choose, dismiss) =>
      FolderPickerSheet(kind: kind, choose: choose, dismiss: dismiss),
);

class _ReloadSignal extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// The picker over the folders Android's index holds. It opens at once and
/// shows the loading, no-music, failed, scanning or list state as the tree
/// provider and the shared index refresh change; the level the user stands in
/// stays. Nothing is written here: [choose] hands the pick to the frame, which
/// runs the caller's `onChosen`.
///
/// [KFolderPickerBody] sits in the frame of [showKFolderPickerFrame] because
/// the slots (notice, banner, rescan row, open-at) change while the sheet is
/// open.
class FolderPickerSheet extends ConsumerStatefulWidget {
  const FolderPickerSheet({
    super.key,
    required this.kind,
    required this.choose,
    required this.dismiss,
  });

  final FolderSheetKind kind;
  final ValueChanged<KFolderLevel> choose;
  final VoidCallback dismiss;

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

  /// The Music suggestion is offered once per sheet: the picker moves there
  /// once, when it is first passed.
  String? _offered;
  String? _openAt;

  bool get _add => widget.kind == FolderSheetKind.add;

  FolderPickerMode get _mode =>
      _add ? FolderPickerMode.add : FolderPickerMode.exclude;

  FolderPickerTree? get _tree => _source?.tree;

  void _rescan() => ref.read(mediaIndexRefreshProvider.notifier).run();

  /// Reads everything the tree is built from again: an input that failed
  /// stays failed until it is invalidated.
  void _readAgain() {
    ref.invalidate(audioFoldersProvider);
    if (ref.read(musicFoldersProvider).hasError) {
      ref.invalidate(musicFoldersProvider);
    }
    ref.invalidate(folderPickerTreeProvider(_mode));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A language change: the level on screen was worded in the old one.
    final l10n = AppLocalizations.of(context);
    final source = _source;
    if (source != null && source.l10n != l10n) {
      source.l10n = l10n;
      _reload.ping();
    }
  }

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

  void _choose(KFolderLevel level) {
    final id = level.id;
    if (id == null || id == MediaStoreFolderPickerSource.topId) return;
    widget.choose(level);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = _source ??= MediaStoreFolderPickerSource(
      mode: _mode,
      l10n: l10n,
    );
    final async = ref.watch(folderPickerTreeProvider(_mode));
    // The picker asks its source again as soon as the new tree is in it, so
    // no frame shows the old level next to the new state.
    ref.listen(folderPickerTreeProvider(_mode), (_, next) {
      _setTree(next);
      _reload.ping();
    });
    _setTree(async);
    final refresh = ref.watch(mediaIndexRefreshProvider);
    final chosen = ref.watch(musicFoldersProvider).value;
    final suggestion = _add ? ref.watch(suggestedFolderProvider).value : null;
    final slots = folderPickerSlots(
      l10n: l10n,
      add: _add,
      async: async,
      refresh: refresh,
      seenFrom: _seenFrom,
      rescan: _rescan,
      readAgain: _readAgain,
    );

    // Music is suggested only after a rescan this sheet saw found music and
    // nothing is chosen yet: the picker opens there once. Nothing is picked
    // for the user.
    final loaded = async.value;
    if (_add &&
        _offered == null &&
        loaded is FolderPickerLoaded &&
        seenRefreshResult(refresh, _seenFrom)?.looked == true &&
        (chosen?.isEmpty ?? false) &&
        suggestion != null &&
        loaded.tree.node(suggestion) != null) {
      _offered = suggestion;
      _openAt = suggestion;
    }

    final notice = slots.notice;
    return KFolderPickerBody(
      source: source,
      texts: folderPickerTexts(l10n, add: _add),
      primaryLabel: (level) =>
          folderPickerPrimaryLabel(l10n, _add, _tree, level),
      primaryEnabled: (level) => folderPickerPrimaryEnabled(_add, _tree, level),
      onChosen: _choose,
      onDismiss: widget.dismiss,
      tapOutsideCloses: true,
      openAt: _openAt,
      banner: slots.banner,
      notice: notice == null
          ? null
          : Padding(
              padding: const EdgeInsets.all(KSpace.x6),
              child: Center(child: notice),
            ),
      listEnd: slots.listEnd,
      reload: _reload,
    );
  }
}
