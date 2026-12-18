import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/folder_tree.dart';
import 'folder_locations.dart';
import 'folder_place.dart';
import 'folder_tile.dart';

/// The levels from the top of the tab down to [place], each with a tap that
/// jumps back to it ([jump]); the last is the open level and has no tap.
///
/// - Several music folders: `All folders › <music folder> › … › <level>`.
/// - One music folder: desktop starts with where it lives (`~/Music`); mobile
///   starts with the music folder itself (the header's small line names the
///   volume).
/// - A folder opened from the flat list: `All folders › <folder>`.
///
/// A music folder whose name another one shares is told apart by its location.
List<KBreadcrumbSegment> folderSegments(
  AppLocalizations l10n,
  FolderPlace place, {
  required bool mobile,
  required void Function(FolderLocation) jump,
}) {
  KBreadcrumbSegment seg(String label, FolderLocation? to) =>
      KBreadcrumbSegment(
        label: label,
        onTap: to == null ? null : () => jump(to),
      );
  switch (place) {
    case NoFoldersPlace() || FlatListPlace():
      return const [];
    case RootsPlace():
      return [seg(l10n.libraryFoldersAll, null)];
    case FlatOpenPlace(:final root, :final node):
      return [
        seg(l10n.libraryFoldersAll, FolderLocation.flatList),
        seg(node.key.isEmpty ? root.node.name : node.name, null),
      ];
    case LevelPlace(:final root, :final node, :final multiRoot):
      final uid = root.source.sourceUid;
      FolderLocation at(String key) => FolderLocation(sourceUid: uid, key: key);
      final parts = node.key == root.node.key
          ? <String>[]
          : root.relativeKey(node.key).split('/');
      final segments = <KBreadcrumbSegment>[];
      final atRoot = parts.isEmpty;
      String location() => switch (root.source) {
        LocalFolderRoot(:final local) => folderLocationLabel(
          l10n,
          local,
          mobile: mobile,
        ),
        CloudFolderRoot(:final accountName, :final isWholeAccount) =>
          mobile || isWholeAccount
              ? accountName
              : '$accountName · ${root.node.name}',
      };
      if (multiRoot) {
        segments.add(seg(l10n.libraryFoldersAll, FolderLocation.top));
        final label = root.ambiguous
            ? (mobile ? '${location()} · ${root.node.name}' : location())
            : root.node.name;
        segments.add(seg(label, atRoot ? null : at(root.node.key)));
      } else {
        segments.add(
          seg(
            mobile ? root.node.name : location(),
            atRoot ? null : at(root.node.key),
          ),
        );
      }
      for (var i = 0; i < parts.length; i++) {
        final key = root.fullKey(parts.sublist(0, i + 1).join('/'));
        final name = root.nodeAt(key)?.name ?? parts[i];
        segments.add(seg(name, i == parts.length - 1 ? null : at(key)));
      }
      return segments;
  }
}

/// "Go to folder": a picker of [levels] (default: all of [all]), indented by
/// their depth in [all], the open one (the last of [all]) selected; choosing
/// another level jumps to it. A panel under [anchor] on desktop, a sheet on the
/// mobile shell.
Future<void> showGoToFolder(
  BuildContext context, {
  required List<KBreadcrumbSegment> all,
  List<KBreadcrumbSegment>? levels,
  GlobalKey? anchor,
}) async {
  final shown = levels ?? all;
  final chosen = await showSelectionPicker<int>(
    context,
    anchor: anchor,
    title: Text(AppLocalizations.of(context).libraryGoToFolder),
    selected: shown.length - 1,
    options: [
      for (var i = 0; i < shown.length; i++)
        SelectionOption(
          value: i,
          leading: const Icon(KIcons.folders),
          title: Padding(
            padding: EdgeInsetsDirectional.only(
              start: KSpace.x4 * all.indexOf(shown[i]),
            ),
            child: Text(shown[i].label),
          ),
        ),
    ],
  );
  if (chosen == null || chosen == shown.length - 1 || !context.mounted) return;
  shown[chosen].onTap?.call();
}

/// [KBreadcrumb] of the desktop Folders bar. The "…" button opens "Go to
/// folder" with the hidden levels (a panel under the breadcrumb) and the open
/// one selected; choosing a level jumps to it.
class FolderBreadcrumb extends StatefulWidget {
  const FolderBreadcrumb({super.key, required this.segments});

  final List<KBreadcrumbSegment> segments;

  @override
  State<FolderBreadcrumb> createState() => _FolderBreadcrumbState();
}

class _FolderBreadcrumbState extends State<FolderBreadcrumb> {
  final GlobalKey _anchor = GlobalKey();

  Future<void> _pick(List<KBreadcrumbSegment> hidden) => showGoToFolder(
    context,
    all: widget.segments,
    levels: [...hidden, widget.segments.last],
    anchor: _anchor,
  );

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: _anchor,
      child: KBreadcrumb(
        segments: widget.segments,
        hiddenTooltip: AppLocalizations.of(context).libraryFoldersHidden,
        onShowHidden: _pick,
      ),
    );
  }
}
